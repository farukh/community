using System.Security.Claims;
using Community.Api.Models;
using Community.Api.Services;
using Xunit;

public class OperatorAccessTests
{
    static ClaimsPrincipal User(string role, string scope="", int version=0) =>
        new(new ClaimsIdentity(new[] { new Claim(ClaimTypes.Role,role),
            new Claim(ClaimTypes.NameIdentifier,"1"),new Claim("nh_scope",scope),
            new Claim("nh_version",version.ToString()) },"test"));

    [Fact] public void AssignmentsAreDenyByDefault()
    {
        Assert.False(OperatorAccess.ValidAssignment("Admin",""));
        Assert.False(OperatorAccess.ValidAssignment("WaterOperator","*"));
        Assert.False(OperatorAccess.ValidAssignment("Manager","lilly"));
        Assert.True(OperatorAccess.ValidAssignment("WaterOperator","lilly"));
        Assert.True(OperatorAccess.ValidAssignment("NamazOperator","lilly-masjid"));
    }
    [Fact] public void OperatorCannotCrossServiceOrSociety()
    {
        var user = User("WaterOperator","lilly");
        Assert.True(OperatorAccess.CanManage(user,"WaterOperator","lilly"));
        Assert.False(OperatorAccess.CanManage(user,"WaterOperator","oleander"));
        Assert.False(OperatorAccess.CanManage(user,"NamazOperator","lilly-masjid"));
        Assert.False(OperatorAccess.CanManage(user,"FiltrationOperator","lilly-a"));
        Assert.False(user.IsInRole("Admin"));
        Assert.True(OperatorAccess.CanManage(User("Manager"),"FiltrationOperator","lilly-a"));
        Assert.False(User("Manager").IsInRole("Admin"));
    }
    [Fact] public void ResetRevokesEarlierSession()
    {
        var account=new Admin { Email="operator@example.test",PasswordHash="",Role="FiltrationOperator",Scope="lilly-a",SessionVersion=1 };
        Assert.False(OperatorAccess.MatchesSession(account,User("FiltrationOperator","lilly-a")));
        Assert.True(OperatorAccess.MatchesSession(account,User("FiltrationOperator","lilly-a",1)));
        Assert.False(OperatorAccess.MatchesSession(account,User("FiltrationOperator","other",1)));
        Assert.False(OperatorAccess.MatchesSession(account,User("Admin","lilly-a",1)));
        account.IsActive=false;
        Assert.False(OperatorAccess.MatchesSession(account,User("FiltrationOperator","lilly-a",1)));
    }
    [Fact] public void LegacyOwnerTokenOnlyAllowedForUnchangedActiveOwner()
    {
        var admin=new Admin { Email="owner@example.test",PasswordHash="" };
        var legacy=new ClaimsPrincipal(new ClaimsIdentity(new[] { new Claim(ClaimTypes.Role,"Admin") },"test"));
        Assert.True(OperatorAccess.MatchesSession(admin,legacy));
        admin.SessionVersion++;
        Assert.False(OperatorAccess.MatchesSession(admin,legacy));
    }
}
