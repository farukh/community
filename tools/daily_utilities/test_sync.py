import datetime as dt
import unittest
from sync import parse_fuel, parse_lpg, parse_pollen, trusted_links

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


class Parsers(unittest.TestCase):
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
