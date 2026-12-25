using Cash.Application.DTOs;
using Cash.Domain.Interfaces;
using MediatR;

namespace Cash.Application.Features.Catalogs.Queries;

public record GetCatalogsQuery() : IRequest<CatalogsDto>;

public class GetCatalogsQueryHandler(IUnitOfWork unitOfWork) : IRequestHandler<GetCatalogsQuery, CatalogsDto>
{
    public async Task<CatalogsDto> Handle(GetCatalogsQuery request, CancellationToken cancellationToken)
    {
        var accounts = await unitOfWork.Accounts.GetAllAsync(cancellationToken);
        var categories = await unitOfWork.Categories.GetAllAsync(cancellationToken);

        return new CatalogsDto(
            accounts.OrderBy(a => a.CreatedAt).ThenBy(a => a.Name).Select(a => new AccountItemDto(a.Id, a.Name, a.AccountType, a.Balance, a.DueDate)).ToList(),
            categories.OrderBy(c => c.Name).Select(c => new CategoryItemDto(c.Id, c.Name, c.Type, c.MonthlyBudget, c.Bucket503020)).ToList()
        );
    }
}
