using System.Net.Http.Json;
using System.Text.Json;
using Microsoft.AspNetCore.Routing;
using Microsoft.Extensions.DependencyInjection;

namespace Cash.Api.Tests;

[Collection(CashApiCollection.Name)]
public class ApiDocsTests(CashApiFixture api)
{
    [Fact]
    public async Task The_document_describes_every_endpoint()
    {
        var document = await api.Anonymous.GetFromJsonAsync<JsonElement>("/openapi/v1.json");
        var operations = document.GetProperty("paths").EnumerateObject()
            .SelectMany(p => p.Value.EnumerateObject().Select(o => (Name: $"{o.Name.ToUpperInvariant()} {p.Name}", Operation: o.Value))).ToList();

        // The document's own route is the only one it leaves out.
        var endpoints = api.Services.GetRequiredService<EndpointDataSource>().Endpoints.OfType<RouteEndpoint>().Count();
        Assert.Equal(endpoints - 1, operations.Count);
        Assert.Empty(operations.Where(o => !o.Operation.TryGetProperty("summary", out _)).Select(o => o.Name));

        // Only these work without a session.
        Assert.Equal(
            ["GET /health", "GET /health/live", "POST /api/auth/child", "POST /api/auth/login", "POST /api/auth/register", "POST /api/auth/reset-password"],
            operations.Where(o => !o.Operation.TryGetProperty("security", out _)).Select(o => o.Name).Order(StringComparer.Ordinal));
    }
}
