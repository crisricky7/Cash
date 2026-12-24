using Cash.Domain;
using Microsoft.AspNetCore.Diagnostics;

namespace Cash.Api;

/// <summary>Turns expected errors into their status code. Anything else stays a 500 without details.</summary>
public class ApiExceptionHandler : IExceptionHandler
{
    public async ValueTask<bool> TryHandleAsync(HttpContext context, Exception exception, CancellationToken ct)
    {
        int? status = exception switch
        {
            InvalidRequestException => StatusCodes.Status400BadRequest,
            UnauthorizedAccessException => StatusCodes.Status401Unauthorized,
            ForbiddenException => StatusCodes.Status403Forbidden,
            KeyNotFoundException => StatusCodes.Status404NotFound,
            ConflictException => StatusCodes.Status409Conflict,
            BadHttpRequestException bad => bad.StatusCode,
            _ => null
        };
        if (status is null) return false;

        await Results.Problem(exception is BadHttpRequestException ? "La solicitud no es válida." : exception.Message, statusCode: status)
            .ExecuteAsync(context);
        return true;
    }
}
