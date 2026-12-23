using Community.Api.Data;
using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Migrations;
#nullable disable
namespace communityApi.Migrations;
[DbContext(typeof(ApplicationDbContext))]
[Migration("20261223091000_AddScopedOperatorsAndFiltration")]
public sealed class AddScopedOperatorsAndFiltration : Migration
{
    protected override void Up(MigrationBuilder m)
    {
        m.AddColumn<string>("Role","Admins","nvarchar(32)", maxLength:32, nullable:false, defaultValue:"Admin");
        m.AddColumn<string>("Scope","Admins","nvarchar(32)", maxLength:32, nullable:false, defaultValue:"");
        m.AddColumn<int>("SessionVersion","Admins","int",nullable:false,defaultValue:0);
        m.CreateTable("OperatorAudits", t => new {
            Id=t.Column<int>("int",nullable:false).Annotation("SqlServer:Identity","1, 1"),
            ActorId=t.Column<int>("int",nullable:false), Action=t.Column<string>("nvarchar(80)",maxLength:80,nullable:false),
            Target=t.Column<string>("nvarchar(100)",maxLength:100,nullable:false), CreatedAtUtc=t.Column<DateTime>("datetime2",nullable:false)
        }, constraints: t=>t.PrimaryKey("PK_OperatorAudits",x=>x.Id));
        m.CreateTable("FiltrationReadings", t=>new {
            Id=t.Column<int>("int",nullable:false).Annotation("SqlServer:Identity","1, 1"),
            Site=t.Column<string>("nvarchar(32)",maxLength:32,nullable:false),
            Kind=t.Column<string>("nvarchar(16)",maxLength:16,nullable:false), SampleTimeUtc=t.Column<DateTime>("datetime2",nullable:false),
            TdsPpm=t.Column<decimal>("decimal(10,2)",precision:10,scale:2,nullable:true),
            Source=t.Column<string>("nvarchar(150)",maxLength:150,nullable:false), Notes=t.Column<string>("nvarchar(500)",maxLength:500,nullable:false),
            RecordedBy=t.Column<int>("int",nullable:false), RecordedAtUtc=t.Column<DateTime>("datetime2",nullable:false)
        },constraints:t=>t.PrimaryKey("PK_FiltrationReadings",x=>x.Id));
        m.CreateIndex("IX_FiltrationReadings_Site_SampleTimeUtc","FiltrationReadings",new[]{"Site","SampleTimeUtc"});
    }
    protected override void Down(MigrationBuilder m)
    { m.DropTable("OperatorAudits"); m.DropTable("FiltrationReadings"); m.DropColumn("Role","Admins"); m.DropColumn("Scope","Admins"); m.DropColumn("SessionVersion","Admins"); }
}
