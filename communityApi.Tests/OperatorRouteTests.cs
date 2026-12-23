using System.IdentityModel.Tokens.Jwt;
using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Security.Claims;
using System.Text;
using Community.Api.Controllers;
using Community.Api.Data;
using Community.Api.Models;
using Community.Api.Services;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Identity;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Data.Sqlite;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Configuration;
using Microsoft.IdentityModel.Tokens;
using Xunit;

namespace Community.Api.Tests;

public class OperatorRouteTests
{
    private const string Key = "unit-tests-only-long-signing-key-neighborhub-operator";
    private const string Issuer = "neighborhub-test";
    private const string Password = "TestOnly-v3-Strong";
    [Fact]
    public async Task HttpRoutesDenyCrossRoleAndRevokedTokens()
    {
        await using var connection = new SqliteConnection("Data Source=:memory:");
        await connection.OpenAsync();
        var builder = WebApplication.CreateBuilder();
        builder.WebHost.UseTestServer();
        builder.Configuration.AddInMemoryCollection(new Dictionary<string,string?> {
            ["Jwt:Key"] = Key, ["Jwt:Issuer"] = Issuer, ["Jwt:Audience"] = Issuer
        });
        builder.Services.AddControllers().AddApplicationPart(typeof(AuthController).Assembly);
        builder.Services.AddDbContext<ApplicationDbContext>(o=>o.UseSqlite(connection));
        builder.Services.AddScoped<IPasswordHasher<Admin>,PasswordHasher<Admin>>();
        builder.Services.AddScoped<TokenService>();
        builder.Services.AddScoped<WaterSupplyService>();
        builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme).AddJwtBearer(options=>{
            options.Events = new JwtBearerEvents { OnTokenValidated=OperatorAccess.ValidateSessionAsync };
            options.TokenValidationParameters = new TokenValidationParameters {
                ValidateIssuer=true, ValidIssuer=Issuer, ValidateAudience=true, ValidAudience=Issuer,
                ValidateLifetime=true, ValidateIssuerSigningKey=true,
                IssuerSigningKey=new SymmetricSecurityKey(Encoding.UTF8.GetBytes(Key))
            };
        });
        builder.Services.AddAuthorization();
        await using var app = builder.Build();
        app.UseAuthentication(); app.UseAuthorization(); app.MapControllers();
        using (var scope=app.Services.CreateScope())
        {
            var db=scope.ServiceProvider.GetRequiredService<ApplicationDbContext>();
            await db.Database.EnsureCreatedAsync();
            var hasher=scope.ServiceProvider.GetRequiredService<IPasswordHasher<Admin>>();
            var owner=new Admin { Email="owner@example.test",PasswordHash="" };
            owner.PasswordHash=hasher.HashPassword(owner,Password);
            db.Admins.Add(owner);
            db.WaterSupplySocieties.Add(new Community.Api.Models.WaterSupply.WaterSupplySociety { Id="lilly",Name="Lilly" });
            await db.SaveChangesAsync();
        }
        await app.StartAsync();
        using var client=app.GetTestClient();

        Assert.Equal(HttpStatusCode.Unauthorized, (await client.GetAsync("/api/admin/operator-accounts/me")).StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await client.GetAsync("/api/filtration-readings")).StatusCode);

        async Task<string> Login(string email) {
            client.DefaultRequestHeaders.Authorization=null;
            var result=await client.PostAsJsonAsync("/api/auth/admin-login",new{email,password=Password});
            Assert.Equal(HttpStatusCode.OK,result.StatusCode);
            return (await result.Content.ReadFromJsonAsync<Community.Api.DTOs.AdminLoginResponse>())!.Token;
        }
        void Bearer(string token)=>client.DefaultRequestHeaders.Authorization=new AuthenticationHeaderValue("Bearer",token);

        var ownerToken=await Login("owner@example.test");
        Bearer(ownerToken);
        Assert.Equal(HttpStatusCode.OK,(await client.GetAsync("/api/admin/operator-accounts")).StatusCode);
        // The pre-migration token lacked nh_scope and nh_version; retain existing owner sessions.
        var legacy = new JwtSecurityToken(Issuer,Issuer,
            [new Claim(ClaimTypes.NameIdentifier,"1"),new Claim(ClaimTypes.Role,"Admin")],
            expires:DateTime.UtcNow.AddMinutes(5),
            signingCredentials:new SigningCredentials(new SymmetricSecurityKey(Encoding.UTF8.GetBytes(Key)),SecurityAlgorithms.HmacSha256));
        Bearer(new JwtSecurityTokenHandler().WriteToken(legacy));
        Assert.Equal(HttpStatusCode.OK,(await client.GetAsync("/api/admin/operator-accounts")).StatusCode);

        Bearer(ownerToken);
        async Task<int> Create(string email,string role,string scope)
        {
            var response=await client.PostAsJsonAsync("/api/admin/operator-accounts",new{email,password=Password,role,scope});
            Assert.Equal(HttpStatusCode.OK,response.StatusCode);
            var json=await response.Content.ReadFromJsonAsync<System.Text.Json.JsonElement>();
            return json.GetProperty("id").GetInt32();
        }
        var waterId=await Create("water@example.test","WaterOperator","lilly");
        var filtrationId=await Create("plant@example.test","FiltrationOperator","lilly-a");
        await Create("manager@example.test","Manager","");
        Assert.Equal(HttpStatusCode.BadRequest,(await client.PostAsJsonAsync("/api/admin/operator-accounts",new{email="intruder@example.test",password=Password,role="Admin",scope=""})).StatusCode);

        var waterToken=await Login("water@example.test");Bearer(waterToken);
        Assert.Equal(HttpStatusCode.OK,(await client.GetAsync("/api/admin/water-supply?societyId=lilly&year=2027&month=1")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden,(await client.GetAsync("/api/admin/water-supply?societyId=oleander&year=2027&month=1")).StatusCode);
        var days=Enumerable.Range(1,31).Select(d=>new{date=new DateOnly(2027,1,d),activeBlockIds=Array.Empty<string>()}).ToArray();
        Assert.Equal(HttpStatusCode.Forbidden,(await client.PutAsJsonAsync("/api/admin/water-supply?societyId=oleander&year=2027&month=1",new{societyId="oleander",year=2027,month=1,days})).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden,(await client.PostAsJsonAsync("/api/admin/water-supply/publish",new{societyId="oleander",year=2027,month=1})).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden,(await client.PostAsJsonAsync("/api/admin/water-supply/unpublish",new{societyId="oleander",year=2027,month=1})).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden,(await client.PutAsJsonAsync("/api/admin/water-supply/reminder-settings",new{dayBeforeMinutes=1,dayBeforeMessage="x",supplyDayMinutes=2,supplyDayMessage="x"})).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden,(await client.GetAsync("/api/admin/operator-accounts")).StatusCode);

        var plantToken=await Login("plant@example.test");Bearer(plantToken);
        var sampleTimeUtc=DateTime.UtcNow;
        Assert.Equal(HttpStatusCode.Forbidden,(await client.PostAsJsonAsync("/api/filtration-readings",new{kind="lab",sampleTimeUtc,tdsPpm=3,source="Test lab",notes="Synthetic data"})).StatusCode);
        var recorded=await client.PostAsJsonAsync("/api/filtration-readings",new{kind="handheld",sampleTimeUtc,tdsPpm=42,source="Test meter",notes="Synthetic test"});
        Assert.Equal(HttpStatusCode.OK,recorded.StatusCode);
        var reading=(await recorded.Content.ReadFromJsonAsync<System.Text.Json.JsonElement>()).GetProperty("id").GetInt32();
        Assert.Equal(HttpStatusCode.Forbidden,(await client.DeleteAsync($"/api/filtration-readings/{reading}")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden,(await client.PutAsJsonAsync($"/api/admin/operator-accounts/{waterId}",new{role="WaterOperator",scope="lilly",isActive=false})).StatusCode);
        client.DefaultRequestHeaders.Authorization=null;
        var publicJson=await client.GetStringAsync("/api/filtration-readings");
        Assert.Contains("Test meter",publicJson);
        Assert.DoesNotContain("recordedBy",publicJson);
        Assert.DoesNotContain("plant@example.test",publicJson);

        var managerToken=await Login("manager@example.test");Bearer(managerToken);
        Assert.Equal(HttpStatusCode.Forbidden,(await client.GetAsync("/api/admin/operator-accounts")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden,(await client.PostAsJsonAsync("/api/admin/operator-accounts",new{email="other@example.test",password=Password,role="Manager",scope=""})).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden,(await client.PutAsJsonAsync($"/api/admin/operator-accounts/{filtrationId}",new{role="FiltrationOperator",scope="lilly-a",isActive=false})).StatusCode);
        Assert.Equal(HttpStatusCode.OK,(await client.PostAsJsonAsync("/api/filtration-readings",new{kind="lab",sampleTimeUtc,source="Test lab reference",notes="Synthetic report scope"})).StatusCode);

        Bearer(ownerToken);
        Assert.Equal(HttpStatusCode.NoContent,(await client.PutAsJsonAsync($"/api/admin/operator-accounts/{filtrationId}",new{role="FiltrationOperator",scope="lilly-a",isActive=false})).StatusCode);
        Bearer(plantToken);
        Assert.Equal(HttpStatusCode.Unauthorized,(await client.GetAsync("/api/admin/operator-accounts/me")).StatusCode);
        Bearer(ownerToken);
        Assert.Equal(HttpStatusCode.OK,(await client.GetAsync("/api/admin/operator-accounts/audit")).StatusCode);
        await app.StopAsync();
    }
}
