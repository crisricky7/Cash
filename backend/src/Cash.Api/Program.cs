using System.Diagnostics;
using System.Security.Claims;
using System.Text;
using System.Threading.RateLimiting;
using Cash.Api;
using Cash.Application;
using Cash.Application.DTOs;
using Cash.Application.Features.Auth.Commands;
using Cash.Application.Features.Catalogs.Queries;
using Cash.Application.Features.Chores;
using Cash.Application.Features.Dashboard.Queries;
using Cash.Application.Features.Households;
using Cash.Application.Features.Transactions.Commands;
using Cash.Domain.Enums;
using Cash.Domain.Interfaces;
using Cash.Infrastructure;
using Cash.Infrastructure.Persistence;
using DotNetEnv;
using MediatR;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.Authorization;
using Microsoft.EntityFrameworkCore;
using Microsoft.IdentityModel.Tokens;

Env.NoClobber().TraversePath().Load();

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddApplication(builder.Configuration["Household:TimeZone"] ?? "America/Guayaquil");
builder.Services.AddInfrastructure(builder.Configuration);
builder.Services.AddHttpContextAccessor();
builder.Services.AddScoped<ICurrentUser, CurrentUser>();
builder.Services.AddSingleton<DataVersion>();
builder.Services.AddProblemDetails();
builder.Services.AddApiDocs();
builder.Services.AddExceptionHandler<ApiExceptionHandler>();
// The browser asks for permission before each kind of request, and remembers the answer.
builder.Services.AddCors(opt => opt.AddPolicy("AllowAll", p => p.AllowAnyOrigin().AllowAnyMethod().AllowAnyHeader().SetPreflightMaxAge(TimeSpan.FromDays(1))));
// Safe over HTTPS: the token travels in a header that another site cannot make the browser send.
builder.Services.AddResponseCompression(opt => opt.EnableForHttps = true);

var jwtSecret = builder.Configuration["Jwt:Secret"];
if (string.IsNullOrWhiteSpace(jwtSecret))
    throw new InvalidOperationException("Falta la variable de entorno Jwt__Secret.");
if (Encoding.UTF8.GetByteCount(jwtSecret) < 32)
    throw new InvalidOperationException("Jwt__Secret debe tener al menos 32 bytes.");
builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
    .AddJwtBearer(opt =>
    {
        opt.TokenValidationParameters = new TokenValidationParameters
        {
            ValidateIssuer = true, ValidateAudience = true, ValidateLifetime = true, ValidateIssuerSigningKey = true,
            ValidIssuer = "Cash.Api", ValidAudience = "Cash.Mobile",
            IssuerSigningKey = new SymmetricSecurityKey(Encoding.UTF8.GetBytes(jwtSecret))
        };
        // A changed password or household closes the sessions that were open.
        opt.Events = new JwtBearerEvents
        {
            OnTokenValidated = async context =>
            {
                // Open apps ask for it every minute. Without this query, the database can sleep meanwhile.
                if (context.Request.Path == DataVersion.Path) return;
                var db = context.HttpContext.RequestServices.GetRequiredService<CashDbContext>();
                if (Guid.TryParse(context.Principal?.FindFirstValue(ICurrentUser.ChildIdClaim), out var childId))
                {
                    var isLinked = int.TryParse(context.Principal?.FindFirstValue(ICurrentUser.SessionVersionClaim), out var linkVersion)
                        && await db.Children.IgnoreQueryFilters().AnyAsync(c => c.Id == childId && c.SessionVersion == linkVersion, context.HttpContext.RequestAborted);
                    if (!isLinked) context.Fail("El dispositivo ya no está vinculado.");
                    return;
                }
                var isCurrent = Guid.TryParse(context.Principal?.FindFirstValue(ClaimTypes.NameIdentifier), out var id)
                    && int.TryParse(context.Principal?.FindFirstValue(ICurrentUser.SessionVersionClaim), out var version)
                    && await db.Users.AnyAsync(u => u.Id == id && u.SessionVersion == version, context.HttpContext.RequestAborted);
                if (!isCurrent) context.Fail("La sesión ya no es válida.");
            }
        };
    });
// The default policy covers every endpoint that asks for authorization, so a child's device only reaches its own.
builder.Services.AddAuthorizationBuilder()
    .SetDefaultPolicy(new AuthorizationPolicyBuilder().RequireAuthenticatedUser().RequireClaim(ClaimTypes.NameIdentifier).Build())
    .AddPolicy(ChoresEndpoints.ChildPolicy, p => p.RequireAuthenticatedUser().RequireClaim(ICurrentUser.ChildIdClaim));

const string AuthLimit = "auth";
var authAttemptsPerMinute = builder.Configuration.GetValue("RateLimit:AuthPerMinute", 10);
// Behind several proxies the connection's address is one of theirs. This header must be one that a proxy always overwrites.
var clientIpHeader = builder.Configuration["RateLimit:ClientIpHeader"];
builder.Services.AddRateLimiter(opt =>
{
    opt.RejectionStatusCode = StatusCodes.Status429TooManyRequests;
    opt.AddPolicy(AuthLimit, context => RateLimitPartition.GetFixedWindowLimiter(
        (string.IsNullOrEmpty(clientIpHeader) ? null : context.Request.Headers[clientIpHeader].FirstOrDefault())
            ?? context.Connection.RemoteIpAddress?.ToString() ?? "unknown",
        _ => new FixedWindowRateLimiterOptions { PermitLimit = authAttemptsPerMinute, Window = TimeSpan.FromMinutes(1) }));
});

var app = builder.Build();
app.UseExceptionHandler();
app.UseResponseCompression();
app.UseCors("AllowAll");
app.UseAuthentication();
app.UseAuthorization();
app.UseRateLimiter();
app.Use(app.Services.GetRequiredService<DataVersion>().CountAsync);

using (var scope = app.Services.CreateScope())
{
    var db = scope.ServiceProvider.GetRequiredService<CashDbContext>();
    await db.Database.MigrateAsync();
}

app.MapOpenApi();

var api = app.MapGroup("/api");

app.MapGet("/health", async (CashDbContext db, CancellationToken ct) =>
    await db.Database.CanConnectAsync(ct) ? Results.Ok(new { status = "ok" }) : Results.StatusCode(503));
// For a host that asks every few seconds: a database that sleeps when idle would never sleep.
// The app compares the uptime with the moment a request failed, to know if it can repeat it.
var readyAt = 0L;
app.Lifetime.ApplicationStarted.Register(() => readyAt = Stopwatch.GetTimestamp());
app.MapGet("/health/live", () => Results.Ok(new { status = "ok", uptimeMs = (long)Stopwatch.GetElapsedTime(readyAt).TotalMilliseconds }));

api.MapPost("/auth/login", async (LoginCommand cmd, ISender sender) => TypedResults.Ok(await sender.Send(cmd))).RequireRateLimiting(AuthLimit);

api.MapPost("/auth/register", async (RegisterMemberCommand cmd, ISender sender) => TypedResults.Ok(await sender.Send(cmd))).RequireRateLimiting(AuthLimit);

api.MapPost("/auth/child", async (LinkDeviceCommand cmd, ISender sender) => TypedResults.Ok(await sender.Send(cmd))).RequireRateLimiting(AuthLimit);

api.MapPost("/auth/reset-password", async (ResetPasswordCommand cmd, ISender sender) => TypedResults.Ok(await sender.Send(cmd))).RequireRateLimiting(AuthLimit);

var protectedApi = api.MapGroup("").RequireAuthorization();

app.MapGet(DataVersion.Path, (DataVersion data) => Results.Ok(new { version = data.Current })).RequireAuthorization();

protectedApi.MapPost("/account/recovery-code", async (NewRecoveryCodeCommand cmd, ISender sender) =>
    Results.Ok(new { recoveryCode = await sender.Send(cmd) })).RequireRateLimiting(AuthLimit);
protectedApi.MapPost("/account/delete", async (DeleteAccountCommand cmd, ISender sender) =>
{
    await sender.Send(cmd);
    return Results.NoContent();
}).RequireRateLimiting(AuthLimit);
protectedApi.MapPut("/family/owner", async (ChangeOwnerCommand cmd, ISender sender) =>
{
    await sender.Send(cmd);
    return Results.NoContent();
}).RequireRateLimiting(AuthLimit);

protectedApi.MapGet("/export", async (ISender sender, CancellationToken ct) => TypedResults.Ok(await sender.Send(new ExportQuery(), ct)));

protectedApi.MapPost("/import", async (ImportCommand cmd, ISender sender, CancellationToken ct) =>
{
    await sender.Send(cmd, ct);
    return Results.NoContent();
});

protectedApi.MapGet("/dashboard", async (int? year, int? month, ISender sender) => TypedResults.Ok(await sender.Send(new GetDashboardQuery(year, month))));

protectedApi.MapGet("/catalogs", async (ISender sender) => TypedResults.Ok(await sender.Send(new GetCatalogsQuery())));

protectedApi.MapGet("/transactions", async (int? year, int? month, IUnitOfWork uow, HouseholdCalendar calendar, CancellationToken ct) =>
{
    var today = calendar.Today;
    var (fromUtc, toUtc) = calendar.MonthRange(year ?? today.Year, month ?? today.Month);
    return TypedResults.Ok((await uow.Transactions.GetBetweenAsync(fromUtc, toUtc, ct)).Select(TransactionDto.From));
});

protectedApi.MapGet("/transactions/recent", async (IUnitOfWork uow, CancellationToken ct) =>
    TypedResults.Ok((await uow.Transactions.GetRecentWithDetailsAsync(500, ct)).Select(TransactionDto.From)));

protectedApi.MapPost("/transactions", async (CreateTransactionRequest req, ISender sender) =>
{
    var id = await sender.Send(new CreateTransactionCommand(req.AccountId, req.CategoryId, req.Amount, req.Type, req.Description, req.Date, req.Id, req.BillId));
    return Results.Created($"/api/transactions/{id}", new { id });
});

protectedApi.MapPut("/transactions/{id:guid}", async (Guid id, UpdateTransactionRequest req, ISender sender) =>
{
    await sender.Send(new UpdateTransactionCommand(id, req.AccountId, req.CategoryId, req.DestinationAccountId, req.Amount, req.Description, req.Date));
    return Results.NoContent();
});

protectedApi.MapGet("/reports/months", async (int? count, ISender sender) => TypedResults.Ok(await sender.Send(new GetMonthsQuery(count ?? 12))));

protectedApi.MapDelete("/transactions/{id:guid}", async (Guid id, ISender sender) =>
{
    await sender.Send(new DeleteTransactionCommand(id));
    return Results.NoContent();
});

app.MapExportEndpoints();
app.MapTransactionSearch();
app.MapCatalogsCrudEndpoints();
app.MapPlanningEndpoints();
app.MapFamilyEndpoints();
app.MapChoresEndpoints();
app.MapShoppingEndpoints();
app.MapPantryEndpoints();
app.MapUpkeepEndpoints();

app.Run();

public record CreateTransactionRequest(Guid AccountId, Guid CategoryId, decimal Amount, TransactionType Type, string? Description, DateTimeOffset? Date = null, Guid? Id = null, Guid? BillId = null);

public record UpdateTransactionRequest(Guid AccountId, Guid? CategoryId, decimal Amount, string? Description, DateTimeOffset Date, Guid? DestinationAccountId = null);

public partial class Program;
