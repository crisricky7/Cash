using System.Security.Claims;
using Cash.Domain.Interfaces;

namespace Cash.Api;

public class CurrentUser(IHttpContextAccessor accessor) : ICurrentUser
{
    private ClaimsPrincipal? Principal => accessor.HttpContext?.User;

    public Guid? UserId => ReadGuid(ClaimTypes.NameIdentifier);
    public Guid? ChildId => ReadGuid(ICurrentUser.ChildIdClaim);
    public Guid? HouseholdId => ReadGuid("householdId");
    public string FullName => Principal?.FindFirstValue("fullName") ?? "Titular";

    private Guid? ReadGuid(string claim) => Guid.TryParse(Principal?.FindFirstValue(claim), out var id) ? id : null;
}
