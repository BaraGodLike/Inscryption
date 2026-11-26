using System.Security.Claims;
using InscryptionBlazor.Application.Rewards;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace InscryptionBlazor.Controllers;

[ApiController]
[Authorize]
[Route("api/rewards")]
public sealed class RewardController(IRewardRepository rewards) : ControllerBase
{
    public sealed record Selection([property: System.Text.Json.Serialization.JsonRequired] int? SelectedId);

    private int? UserId => int.TryParse(User.FindFirstValue(ClaimTypes.NameIdentifier), out var id) ? id : null;

    [HttpGet("availability")]
    public async Task<IActionResult> Availability() => UserId is int userId
        ? Ok(new { available = await rewards.IsAvailableAsync(userId) })
        : Unauthorized();

    [HttpGet]
    [ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
    public async Task<IActionResult> GetNext()
    {
        if (UserId is not int userId) return Unauthorized();
        try { return await rewards.GetNextAsync(userId) is { } reward ? Ok(reward) : NoContent(); }
        catch (RewardOperationException ex) { return Conflict(new { error = ex.Message }); }
    }

    [HttpPost("{rewardId:int}/claim")]
    public async Task<IActionResult> Claim(int rewardId, Selection selection)
    {
        if (UserId is not int userId) return Unauthorized();
        try
        {
            await rewards.ClaimAsync(userId, rewardId, selection.SelectedId);
            return NoContent();
        }
        catch (RewardOperationException ex) { return Conflict(new { error = ex.Message }); }
    }
}
