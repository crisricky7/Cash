using System.Text.RegularExpressions;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.OpenApi;
using Microsoft.OpenApi;

namespace Cash.Api;

/// <summary>The OpenAPI document, at /openapi/v1.json. A test fails when an endpoint has no summary here.</summary>
public static class ApiDocs
{
    private const string Scheme = "Bearer";

    private static readonly Dictionary<string, string> Summaries = new()
    {
        ["GET /health"] = "Tell whether the API and its database respond",
        ["GET /health/live"] = "Tell whether the API responds, without using the database",
        ["GET /api/version"] = "Tell whether something may have changed since the last answer",

        ["POST /api/auth/register"] = "Create an account with its household, or join one with an invitation",
        ["POST /api/auth/login"] = "Log in and get a token",
        ["POST /api/auth/reset-password"] = "Change a forgotten password with the recovery code",
        ["POST /api/auth/child"] = "Link a child's device with a code that works once",
        ["POST /api/account/recovery-code"] = "Replace your own recovery code. Needs the password",
        ["POST /api/account/delete"] = "Delete your own account, and the household when nobody else is in it. Needs the password",

        ["GET /api/family"] = "List the members, and the pending invitations for the owner",
        ["PUT /api/family/owner"] = "Make another member the owner. Needs the owner's password",
        ["POST /api/family/invitations"] = "Invite a person. Owner only",
        ["DELETE /api/family/invitations/{id}"] = "Cancel an invitation. Owner only",
        ["DELETE /api/family/members/{id}"] = "Take a person out, or leave with your own id and get a new session",
        ["POST /api/family/members/{id}/recovery-code"] = "Create a recovery code for another member. Owner only",
        ["POST /api/family/join"] = "Join a household with an existing account, when its own household is empty",
        ["GET /api/export"] = "Get a copy of everything the household recorded, as the import takes it",
        ["POST /api/import"] = "Put the data of one device, or a copy of a household, into an empty one. Owner only",

        ["GET /api/dashboard"] = "Balance, totals, spending by member and budgets of a month",
        ["GET /api/reports/months"] = "Income, expenses and spending by category of the last months",
        ["GET /api/reports/export-csv"] = "Export transactions as CSV, with the filters of the search",

        ["GET /api/transactions"] = "List the transactions of a month",
        ["GET /api/transactions/recent"] = "List the last 500 transactions",
        ["GET /api/transactions/search"] = "Find transactions, newest first, in pages. The first page has the totals",
        ["POST /api/transactions"] = "Record an income or an expense. The same id is recorded once",
        ["PUT /api/transactions/{id}"] = "Correct a transaction and the balances it changed",
        ["DELETE /api/transactions/{id}"] = "Delete a transaction and undo its effect on balances",

        ["GET /api/catalogs"] = "List the accounts and categories",
        ["POST /api/catalogs/accounts"] = "Add an account. A loan is an account of type Préstamo",
        ["PUT /api/catalogs/accounts/{id}"] = "Change an account. The balance stays when it is not sent",
        ["PUT /api/catalogs/accounts/{id}/due-date"] = "Set or remove the payment date of a loan",
        ["DELETE /api/catalogs/accounts/{id}"] = "Delete an account that has no transactions",
        ["POST /api/catalogs/accounts/transfer"] = "Move money between two accounts",
        ["POST /api/catalogs/categories"] = "Add a category",
        ["PUT /api/catalogs/categories/{id}"] = "Change a category. Its type stays the same",
        ["DELETE /api/catalogs/categories/{id}"] = "Delete a category that nothing uses",

        ["GET /api/bills"] = "List the recurring bills and incomes",
        ["POST /api/bills"] = "Add a recurring bill. One in an income category is a recurring income",
        ["PUT /api/bills/{id}"] = "Change a recurring bill",
        ["POST /api/bills/{id}/pay"] = "Pay this month's bill and record the transaction",
        ["POST /api/bills/{id}/payments"] = "Mark this month's bill as paid with a recorded transaction",
        ["DELETE /api/bills/{id}"] = "Delete a recurring bill. Its transactions stay",
        ["GET /api/installments"] = "List the credit card installment plans",
        ["POST /api/installments"] = "Add an installment plan",
        ["POST /api/installments/{id}/pay"] = "Pay the next installment and record the expense",
        ["DELETE /api/installments/{id}"] = "Delete an installment plan. Its transactions stay",
        ["GET /api/goals"] = "List the savings goals",
        ["POST /api/goals"] = "Add a savings goal",
        ["PUT /api/goals/{id}"] = "Change a savings goal",
        ["POST /api/goals/{id}/contributions"] = "Add money to a goal. Balances do not change",
        ["DELETE /api/goals/{id}"] = "Delete a savings goal",

        ["GET /api/shopping"] = "List the shopping items",
        ["POST /api/shopping"] = "Add an item to the shopping list",
        ["PUT /api/shopping/{id}"] = "Change a shopping item",
        ["PUT /api/shopping/{id}/checked"] = "Mark an item as in the cart, or not",
        ["DELETE /api/shopping/{id}"] = "Remove a shopping item",
        ["POST /api/shopping/checkout"] = "Record one expense, remove what was bought and fill it up in the pantry",

        ["GET /api/pantry"] = "List what there is at home",
        ["POST /api/pantry"] = "Add a product to the pantry",
        ["PUT /api/pantry/{id}"] = "Change the name or the expiry date of a product",
        ["PUT /api/pantry/{id}/level"] = "Say how much is left of a product",
        ["DELETE /api/pantry/{id}"] = "Remove a product from the pantry",

        ["GET /api/upkeep"] = "List the maintenance and what expires",
        ["POST /api/upkeep"] = "Add a maintenance or an expiry date",
        ["PUT /api/upkeep/{id}"] = "Change a maintenance or an expiry date",
        ["POST /api/upkeep/{id}/complete"] = "Mark it as done or renewed, set its next date and record its cost",
        ["DELETE /api/upkeep/{id}"] = "Delete a maintenance or an expiry date. Its transactions stay",

        ["GET /api/children"] = "List the children with their chores, requests and minutes",
        ["POST /api/children"] = "Add a child",
        ["PUT /api/children/{id}"] = "Change a child",
        ["DELETE /api/children/{id}"] = "Delete a child and their chores",
        ["POST /api/children/{id}/minutes"] = "Give or take minutes",
        ["GET /api/children/{id}/weeks"] = "Chores done and minutes earned and used in the last four weeks",
        ["PUT /api/children/{id}/limits"] = "Set the minutes per day and the hours when they can be used",
        ["POST /api/children/{id}/timer/start"] = "Start using a child's minutes",
        ["POST /api/children/{id}/timer/stop"] = "Stop using a child's minutes",
        ["POST /api/children/{id}/link-code"] = "Create a code to link the child's device",
        ["DELETE /api/children/{id}/devices"] = "Unlink the child's devices",
        ["POST /api/chores"] = "Add a chore",
        ["PUT /api/chores/{id}"] = "Change a chore",
        ["DELETE /api/chores/{id}"] = "Delete a chore",
        ["POST /api/chores/{id}/done"] = "Mark a chore as done and give its minutes",
        ["POST /api/chore-requests/{id}/approve"] = "Approve a chore that a child marked as done",
        ["POST /api/chore-requests/{id}/reject"] = "Reject a chore that a child marked as done",
        ["GET /api/child"] = "The child's own chores and minutes. Child's device only",
        ["POST /api/child/chores/{id}/done"] = "Ask for approval of a chore. Child's device only",
        ["POST /api/child/timer/start"] = "Start using minutes. Child's device only",
        ["POST /api/child/timer/stop"] = "Stop using minutes. Child's device only"
    };

    public static void AddApiDocs(this IServiceCollection services) => services.AddOpenApi(options =>
    {
        options.AddDocumentTransformer((document, _, _) =>
        {
            document.Info = new OpenApiInfo
            {
                Title = "Casmy API", Version = "v1",
                Description = "Shared household economy. Every request reads and writes only the household of its token."
            };
            document.Components ??= new OpenApiComponents();
            document.Components.SecuritySchemes ??= new Dictionary<string, IOpenApiSecurityScheme>();
            document.Components.SecuritySchemes[Scheme] = new OpenApiSecurityScheme
            {
                Type = SecuritySchemeType.Http, Scheme = "bearer", BearerFormat = "JWT",
                Description = "The token from login or registration. A child's device has its own kind of token."
            };
            return Task.CompletedTask;
        });
        options.AddOperationTransformer((operation, context, _) =>
        {
            // {id:guid} is {id} in the document.
            var path = "/" + Regex.Replace(context.Description.RelativePath?.TrimEnd('/') ?? "", @":\w+}", "}");
            operation.Summary = Summaries.GetValueOrDefault($"{context.Description.HttpMethod} {path}");
            operation.Tags = new HashSet<OpenApiTagReference> { new(path.Split('/') is [_, "api", var area, ..] ? area : "health", context.Document) };
            if (context.Description.ActionDescriptor.EndpointMetadata.OfType<IAuthorizeData>().Any())
                operation.Security = [new OpenApiSecurityRequirement { [new OpenApiSecuritySchemeReference(Scheme, context.Document)] = [] }];
            return Task.CompletedTask;
        });
    });
}
