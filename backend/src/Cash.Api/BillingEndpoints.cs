using System.Security.Cryptography;
using System.Text;
using Cash.Application.DTOs;
using Cash.Infrastructure.Payments;

namespace Cash.Api;

public static class BillingEndpoints
{
    public static void MapBillingEndpoints(this IEndpointRouteBuilder app)
    {
        var group = app.MapGroup("/api/billing");
        var signedIn = group.MapGroup("").RequireAuthorization();

        signedIn.MapPost("/payphone/prepare", (PayphonePrepareRequest req, PayphoneGatewayService service) =>
            Results.Ok(service.PrepareCheckout(req)));

        signedIn.MapPost("/payphone/confirm", async (PayphoneConfirmRequest req, PayphoneGatewayService service, IHostEnvironment env, CancellationToken ct) =>
        {
            // A missing token must never approve payments on a real server.
            if (!service.IsConfigured && !env.IsDevelopment())
                return Results.Problem("Los pagos no están configurados.", statusCode: 503);
            var res = await service.ConfirmTransactionAsync(req, ct);
            return res.Success ? Results.Ok(res) : Results.BadRequest(res);
        });

        // RevenueCat sends the value configured in its dashboard in the Authorization header.
        group.MapPost("/revenuecat/webhook", (HttpRequest httpRequest, RevenueCatWebhookPayload payload, IConfiguration config) =>
        {
            var secret = config["RevenueCat:WebhookSecret"];
            if (string.IsNullOrWhiteSpace(secret)) return Results.Problem("RevenueCat no está configurado.", statusCode: 503);
            if (!CryptographicOperations.FixedTimeEquals(Encoding.UTF8.GetBytes(httpRequest.Headers.Authorization.ToString()), Encoding.UTF8.GetBytes(secret)))
                return Results.Unauthorized();

            var evt = payload.Event;
            if (evt is null) return Results.BadRequest(new { message = "Evento vacío" });
            var isProActive = evt.Type is "INITIAL_PURCHASE" or "RENEWAL" or "UNCANCELLATION";
            return Results.Ok(new { received = true, eventType = evt.Type, appUserId = evt.App_User_Id, store = evt.Store, proActive = isProActive });
        });

        // Simulated: it does not check the receipt, so it only exists in development.
        signedIn.MapPost("/revenuecat/verify", (RevenueCatMobileVerifyRequest req, IHostEnvironment env) => env.IsDevelopment()
            ? Results.Ok(new { success = true, entitlement = "cash_pro", store = req.Store, productId = req.ProductId, activatedAt = DateTime.UtcNow })
            : Results.Problem("La verificación de compras no está disponible.", statusCode: 503));
    }
}
