import datetime as dt
import unittest
from sync import parse_fuel, parse_lpg, parse_pollen, trusted_links, parse_pso_fuel, parse_pmd_new, parse_pso_lpg_observation, POLLEN_TYPES

TODAY=dt.date(2026,12,24)
URL="https://price.ogra.org.pk/publication/1/download"
FUEL="""PRESS RELEASE
the December 23, 2026
the revised ex-depot prices of petroleum products (Rs./litre) are as follows:
 Product Existing (23-Dec-26) New (24-Dec-26) Increase/(Decrease)
 Petrol (MS) 302.00 303.00 1.00
 Diesel (HSD) 313.00 314.00 1.00
"""
LPG="""Notified LPG Producer Prices Rs./ Ton Rs./ 11.8 kg Cylinder
December-2026 (w.e.f. 01-12-2026) 252,775.47 2,982.75
Notified LPG Consumer Prices Rs./ Ton Rs./ 11.8 kg Cylinder
December-2026 (w.e.f. 01-12-2026) 294,075.47 3,470.09
"""
POLLEN="""<h4>Islamabad Pollen Count (Last 24 Hours) Last Updated: December 24, 2026 PST</h4>
<table><tr><th>Type</th><th>H-8</th><th>Category</th></tr>
<tr><td>TOTAL</td><td>372</td><td></td></tr></table>"""


PSO_TABLE = """<li><a class="uk-accordion-title" href="javascript:;">Effective From: December 24, 2026 <img /></a>
<table><tr><th>Product Name</th><th>Rs./Litre</th></tr>
<tr><td>PREMIER EURO 5</td><td>Rs.303/Ltr</td></tr>
<tr><td>HI-CETANE DIESEL EURO 5</td><td>Rs.314/Ltr</td></tr></table>
<p>Prices are
 exclusive of
 applicable freight charges.</p></li>"""
LPG_CARD = """<label>LPG (Liquid Petroleum Gas)</label>
<p class="fptitle lpg-unit-price" data-prices="{&quot;karachi&quot;:&quot;478.51&quot;,&quot;rawalpindi&quot;:&quot;509.86&quot;}">Rs.478.51/KG</p>"""

def pmd_page():
    rows = "".join(
        "rows.push({type: \"" + kind + "\", 'H-8': \"" +
        {"Alternaria":"41", "Grasses":"07"}.get(kind,"00") +
        "\", 'E-8': null, 'G-6': null, 'F-10': null, category: \"Low\"});"
        for kind in sorted(POLLEN_TYPES))
    return ('<h2>Islamabad Pollen Count <small>(Last 24 Hours)</small></h2>'
            '<div id="lastUpdated">Last Updated: December 24, 2026</div>'
            '<script>const initialRows = (function() { const rows = []; '+
            rows+' return rows; })(); </script>')


class Parsers(unittest.TestCase):
    def test_pso_dated_table_and_duplicate_conflict(self):
        rows=parse_pso_fuel(PSO_TABLE+PSO_TABLE.replace("303/Ltr","303.00/Ltr")+PSO_TABLE.replace("December 24","Dec 08"),TODAY)
        self.assertEqual({"petrol_pso_listed":303,"hsd_pso_listed":314},
                         {r["key"]:r["reading"]["value"] for r in rows})
        self.assertEqual([],parse_pso_fuel(PSO_TABLE,TODAY+dt.timedelta(days=1)))
        self.assertEqual([],parse_pso_fuel(PSO_TABLE+PSO_TABLE.replace("Rs.303/Ltr","Rs.302/Ltr"),TODAY))
        self.assertEqual([],parse_pso_fuel(PSO_TABLE.replace("Rs./Litre","Rs./KG"),TODAY))
        self.assertEqual([],parse_pso_fuel(PSO_TABLE.replace("exclusive of\n applicable freight charges","inclusive of freight"),TODAY))
        self.assertEqual([],parse_pso_fuel(LPG_CARD,TODAY))

    def test_undated_pso_lpg_is_observation_not_effective_date(self):
        observed=parse_pso_lpg_observation(LPG_CARD+LPG_CARD,TODAY)
        self.assertEqual(observed["value"],"509.86")
        self.assertEqual(observed["city"],"Rawalpindi")
        self.assertIsNone(observed["effectiveOn"])
        self.assertEqual(observed["observedOn"],"2026-12-24")
        self.assertIsNone(parse_pso_lpg_observation(LPG_CARD+LPG_CARD.replace("509.86","599.99"),TODAY))

    def test_pmd_literal_current_complete_h8(self):
        page=pmd_page()
        result=parse_pmd_new(page,TODAY)
        self.assertEqual(48,result[0]["reading"]["value"])
        self.assertEqual([],parse_pmd_new(page,TODAY+dt.timedelta(days=1)))
        self.assertEqual([],parse_pmd_new(page.replace("'H-8': \"41\"","'H-8': null"),TODAY))
        self.assertEqual([],parse_pmd_new(page.replace('type: "Acacia"','type: "Other"'),TODAY))
        self.assertEqual([],parse_pmd_new(page.replace('type: "Acacia"','type: someExpression()'),TODAY))

    def test_fuel_pair_and_date(self):
        data=parse_fuel(FUEL,URL,TODAY)
        self.assertEqual([303,314],[r["reading"]["value"] for r in data])
        self.assertEqual([],parse_fuel(FUEL,URL,TODAY+dt.timedelta(days=1)))
        extended=parse_fuel(FUEL+"\nValid through 26-Dec-26\n",URL,TODAY+dt.timedelta(days=1))
        self.assertEqual("2026-12-26",extended[0]["reading"]["validThrough"])
        self.assertEqual([],parse_fuel(FUEL.replace("314.00 1.00","314.00 2.00"),URL,TODAY))

    def test_lpg_consumer_not_producer(self):
        data=parse_lpg(LPG,URL,TODAY)
        self.assertEqual([294.08,3470.09],[r["reading"]["value"] for r in data])
        self.assertEqual("2026-12-31",data[0]["reading"]["validThrough"])
        self.assertEqual([],parse_lpg(LPG.split("Notified LPG Consumer")[0],URL,TODAY))
        self.assertEqual([],parse_lpg(LPG,URL,dt.date(2027,1,1)))

    def test_pollen_today_station(self):
        result=parse_pollen(POLLEN,TODAY)
        self.assertEqual(372,result[0]["reading"]["value"])
        self.assertEqual("H-8, Islamabad",result[0]["reading"]["station"])
        self.assertEqual([],parse_pollen(POLLEN.replace("December 24","December 21"),TODAY))
        self.assertEqual([],parse_pollen(POLLEN.replace("H-8","Unknown"),TODAY))

    def test_disclaimer_and_bad_domain(self):
        with self.assertRaises(ValueError):
            trusted_links('<meta content="Independent informational website">',URL)
        self.assertEqual([URL],trusted_links('<a href="'+URL+'">official</a><a href="https://ogra.org.pk.evil/download/1">bad</a><a href="https://www.ogra.org.pk/index.php/download/1">unverified legacy</a>',URL))


if __name__=="__main__":
    unittest.main()
