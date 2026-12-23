using System.Text;
using Cash.Api;
using Cash.Application;
using Cash.Application.DTOs;
using Cash.Application.Features.Auth.Commands;
using Cash.Application.Features.Catalogs.Queries;
using Cash.Application.Features.Dashboard.Queries;
using Cash.Application.Features.Transactions.Commands;
using Cash.Domain.Enums;
using Cash.Domain.Interfaces;
using Cash.Infrastructure;
using Cash.Infrastructure.Payments;
using Cash.Infrastructure.Persistence;
using DotNetEnv;
using MediatR;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.EntityFrameworkCore;
using Microsoft.IdentityModel.Tokens;

Env.NoClobber().TraversePath().Load();

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddApplication(builder.Configuration["Household:TimeZone"] ?? "America/Guayaquil");
builder.Services.AddInfrastructure(builder.Configuration);
builder.Services.AddHttpContextAccessor();
builder.Services.AddScoped<ICurrentUser, CurrentUser>();
builder.Services.AddProblemDetails();
builder.Services.AddExceptionHandler<ApiExceptionHandler>();
builder.Services.AddHttpClient<PayphoneGatewayService>();
builder.Services.AddCors(opt => opt.AddPolicy("AllowAll", p => p.AllowAnyOrigin().AllowAnyMethod().AllowAnyHeader()));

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
    });
builder.Services.AddAuthorization();

var app = builder.Build();
app.UseExceptionHandler();
app.UseCors("AllowAll");
app.UseAuthentication();
app.UseAuthorization();

using (var scope = app.Services.CreateScope())
{
    var db = scope.ServiceProvider.GetRequiredService<CashDbContext>();
    await db.Database.MigrateAsync();
}

var api = app.MapGroup("/api");

api.MapPost("/auth/login", async (LoginCommand cmd, ISender sender) => Results.Ok(await sender.Send(cmd)));

api.MapPost("/auth/register", async (RegisterMemberCommand cmd, ISender sender) => Results.Ok(await sender.Send(cmd)));

var protectedApi = api.MapGroup("").RequireAuthorization();

protectedApi.MapGet("/dashboard", async (int? year, int? month, ISender sender) => Results.Ok(await sender.Send(new GetDashboardQuery(year, month))));

protectedApi.MapGet("/catalogs", async (ISender sender) => Results.Ok(await sender.Send(new GetCatalogsQuery())));

protectedApi.MapGet("/transactions", async (int? year, int? month, IUnitOfWork uow, HouseholdCalendar calendar, CancellationToken ct) =>
{
    var today = calendar.Today;
    var (fromUtc, toUtc) = calendar.MonthRange(year ?? today.Year, month ?? today.Month);
    return Results.Ok((await uow.Transactions.GetBetweenAsync(fromUtc, toUtc, ct)).Select(TransactionDto.From));
});

protectedApi.MapPost("/transactions", async (CreateTransactionRequest req, ISender sender) =>
{
    var id = await sender.Send(new CreateTransactionCommand(req.AccountId, req.CategoryId, req.Amount, req.Type, req.Description, req.Date));
    return Results.Created($"/api/transactions/{id}", new { id });
});

protectedApi.MapDelete("/transactions/{id:guid}", async (Guid id, ISender sender) =>
{
    await sender.Send(new DeleteTransactionCommand(id));
    return Results.NoContent();
});

app.MapExportEndpoints();
app.MapBillingEndpoints();
app.MapCatalogsCrudEndpoints();
app.MapPlanningEndpoints();
app.MapFamilyAndStoriesEndpoints();
app.MapSmartFeaturesEndpoints();

app.Run();

public record CreateTransactionRequest(Guid AccountId, Guid CategoryId, decimal Amount, TransactionType Type, string? Description, DateTimeOffset? Date = null);

public partial class Program;
