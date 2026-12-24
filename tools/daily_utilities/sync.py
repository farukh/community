"""Conservative official-source sync. No AI, no fallback estimates, no redirects off source."""
import argparse
import calendar
import datetime as dt
from decimal import Decimal
from html.parser import HTMLParser
import json
import os
import re
import subprocess
import urllib.request
import urllib.robotparser
from urllib.parse import urljoin, urlparse, urlencode

PKT = dt.timezone(dt.timedelta(hours=5))
OGRA = "OGRA (official publication)"
PMD = "PMD (official station reading)"
OGRA_HOSTS = {"price.ogra.org.pk"}
POLLEN_URL = "https://rnd.pmd.gov.pk/new/index.php"
PMD_NEW_URL = "https://weather.gov.pk/rnd/pollen-data"
PSO_URL = "https://psopk.com/en/fuels/fuel-prices"
PSO = "PSO (published rates excluding freight)"
USER_AGENT = "NeighborHub public data feasibility check"
POLLEN_TYPES = {"Acacia", "Alternaria", "Cannabis", "Dandelion", "Eucalyptus", "Grasses", "Paper Mulberry", "Pines"}


class Page(HTMLParser):
    def __init__(self, html):
        super().__init__(convert_charrefs=True)
        self.links, self.rows, self.row, self.cell = [], [], None, None
        self.data = []
        self.feed(html)

    def handle_starttag(self, tag, attrs):
        if tag == "a":
            href = dict(attrs).get("href")
            if href:
                self.links.append(href)
        elif tag == "tr":
            self.row = []
        elif tag in ("td", "th") and self.row is not None:
            self.cell = []

    def handle_data(self, data):
        if data.strip():
            self.data.append(data.strip())
        if self.cell is not None:
            self.cell.append(data.strip())

    def handle_endtag(self, tag):
        if tag in ("td", "th") and self.cell is not None:
            self.row.append(" ".join(self.cell).strip())
            self.cell = None
        elif tag == "tr" and self.row is not None:
            self.rows.append(self.row)
            self.row = None


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def fetch(url, hosts):
    parsed = urlparse(url)
    if parsed.scheme != "https" or parsed.hostname not in hosts or parsed.port not in (None, 443) or parsed.username:
        raise ValueError("URL is outside approved source")
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.build_opener(NoRedirect()).open(request, timeout=18) as response:
        data = response.read(5_000_001)
        if len(data) > 5_000_000:
            raise ValueError("document too large")
        return data


def reading(key, value, start, end, source, url, station=None):
    n = Decimal(value.replace(",", ""))
    if not (0 <= n <= 1000000) or n != n.quantize(Decimal("0.01")):
        raise ValueError("invalid numerical precision or range")
    if key != "pollen_islamabad" and n < Decimal("0.01"):
        raise ValueError("invalid fuel rate")
    return {"key": key, "reading": {"value": float(n), "effectiveOn": start.isoformat(),
            "validThrough": end.isoformat(), "sourceName": source, "sourceUrl": url,
            "station": station, "visible": True}}


def parse_fuel(text, url, today):
    if not re.search(r"ex.depot prices of petroleum products", text, re.I) or not re.search(r"Rs\.\s*/\s*litre", text, re.I):
        return []
    header = re.search(r"Existing\s*\(([^)]*)\)\s*New\s*\(([^)]*)\)", text, re.I)
    if not header:
        return []
    date = dt.datetime.strptime(header[2].strip(), "%d-%b-%y").date()
    # Daily pricing is the current official mechanism. Without an explicit end date,
    # expiry is the effective day, not an invented range or rolling extension.
    ends=re.findall(r"\bValid\s+through\s+(\d{1,2}-[A-Za-z]{3}-\d{2})\b",text,re.I)
    if len(ends)>1:
        return []
    end=dt.datetime.strptime(ends[0], "%d-%b-%y").date() if ends else date
    if not date <= today <= end or (end-date).days>31:
        return []
    rows = []
    for key, label in [("petrol_ex_depot", r"Petrol\s*\(MS\)"), ("hsd_ex_depot", r"Diesel\s*\(HSD\)")]:
        match = re.findall(r"^\s*" + label + r"\s+([\d,]+\.\d{2})\s+([\d,]+\.\d{2})\s+([+-]?[\d,]+\.\d{2})\s*$", text, re.M | re.I)
        if len(match) != 1:
            return []
        old, new, change = (Decimal(x.replace(",", "")) for x in match[0])
        if new-old != change:
            return []
        rows.append(reading(key, str(new), date, end, OGRA, url))
    return rows


def parse_lpg(text, url, today):
    first = today.replace(day=1)
    end = today.replace(day=calendar.monthrange(today.year, today.month)[1])
    # Only the consumer section, never a producer-only announcement. Require both independent unit columns.
    if not re.search(r"Notified\s+LPG\s+Consumer\s+Prices", text, re.I):
        return []
    section = re.split(r"Notified\s+LPG\s+Consumer\s+Prices", text, maxsplit=1, flags=re.I)[1]
    if not re.search(r"Rs\.\s*/\s*Ton", section[:350], re.I) or not re.search(r"11\.8\s*kg", section[:350], re.I):
        return []
    values = re.findall(r"^\s*"+first.strftime("%B")+r"-"+str(first.year)+r"\s*\(w\.e\.f\.\s*([0-9]{2}-[0-9]{2}-[0-9]{4})\)\s+([\d,]+\.\d{2})\s+([\d,]+\.\d{2})\s*$",section,re.I|re.M)
    if len(values)!=1 or dt.datetime.strptime(values[0][0], "%d-%m-%Y").date()!=first:
        return []
    ton = Decimal(values[0][1].replace(",", ""))
    cylinder = Decimal(values[0][2].replace(",", ""))
    if abs(ton*Decimal("0.0118")-cylinder)>Decimal("0.02"):
        return []
    return [reading("lpg_consumer_kg", str((ton/1000).quantize(Decimal("0.01"))),first,end,OGRA,url),
            reading("lpg_consumer_cylinder", str(cylinder),first,end,OGRA,url)]


def parse_pollen(html,today):
    page=Page(html)
    date=re.search(r"Last Updated:\s*([A-Za-z]+ \d{1,2}, \d{4})\s*(?:PST|PKT)", " ".join(page.data), re.I)
    if not date or dt.datetime.strptime(date[1],"%B %d, %Y").date()!=today:
        return []
    header=[r for r in page.rows if len(r)>=3 and r[0].lower()=="type" and r[1]=="H-8"]
    rows=[r for r in page.rows if len(r)>=2 and r[0].upper()=="TOTAL"]
    if len(header)!=1 or len(rows)!=1 or not re.fullmatch(r"\d+",rows[0][1]):
        return []
    return [reading("pollen_islamabad",rows[0][1],today,today,PMD,POLLEN_URL,"H-8, Islamabad")]



def robots_allowed(url):
    """Use robots rules for this low-frequency public data check; deny on uncertainty."""
    p=urlparse(url)
    robot_url=f"https://{p.hostname}/robots.txt"
    rules=fetch(robot_url,{p.hostname}).decode("utf-8")
    robot=urllib.robotparser.RobotFileParser()
    robot.parse(rules.splitlines())
    if not re.search(r"(?im)^User-agent:",rules):
        return False
    return robot.can_fetch(USER_AGENT,url)


def parse_english_date(text):
    for fmt in ("%B %d, %Y","%b %d, %Y"):
        try:
            return dt.datetime.strptime(text,fmt).date()
        except ValueError:
            pass
    return None


def parse_pso_fuel(html,today):
    """Read the dated POL price table, not undated/other-city headline cards."""
    html=re.sub(r"<!--.*?-->|<script\b[^>]*>.*?</script>","",html,flags=re.S|re.I)
    anchors=list(re.finditer(r"""<a\b[^>]*\bclass\s*=\s*["'][^"']*\buk-accordion-title\b[^"']*["'][^>]*>.*?</a>""",html,re.I|re.S))
    results=[]
    for index,m in enumerate(anchors):
        header=" ".join(" ".join(Page(m[0]).data).split())
        d=re.fullmatch(r"Effective\s+From:\s*([A-Za-z]+ \d{1,2}, \d{4})",header,re.I)
        if not d or parse_english_date(d[1])!=today:
            continue
        body=Page(html[m.end():anchors[index+1].start() if index+1<len(anchors) else len(html)])
        labels={"PREMIER EURO 5":"petrol_pso_listed","HI-CETANE DIESEL EURO 5":"hsd_pso_listed"}
        found=[r for r in body.rows if r and " ".join(r[0].split()).upper() in labels]
        if not found:
            continue  # Other dated products are not the POL table.
        if len(found)!=2 or len({" ".join(r[0].split()).upper() for r in found})!=2:
            return []
        if not any(len(r)==2 and r[0].lower()=="product name" and re.fullmatch(r"Rs\.?\s*/\s*Litre",r[1],re.I) for r in body.rows):
            return []
        if not re.search(r"Prices are exclusive of applicable freight charges", " ".join(" ".join(body.data).split()),re.I):
            return []
        values={}
        for r in found:
            if len(r)!=2:
                return []
            v=re.fullmatch(r"Rs\.?\s*([\d,]+(?:\.\d{1,2})?)\s*/\s*Ltr",r[1],re.I)
            if not v:
                return []
            values[labels[" ".join(r[0].split()).upper()]]=str(Decimal(v[1].replace(",","")).quantize(Decimal("0.01")))
        results.append(values)
    if not results or any(x!=results[0] for x in results[1:]):
        return []
    return [reading(k,v,today,today,PSO,PSO_URL) for k,v in results[0].items()]


def parse_pso_lpg_observation(html,today):
    """Undated city-specific LPG card: diagnose only, never a current candidate."""
    class LPGCard(HTMLParser):
        def __init__(self):
            super().__init__(convert_charrefs=True)
            self.prices=[]
        def handle_starttag(self,tag,attrs):
            attrs=dict(attrs)
            if tag=="p" and "lpg-unit-price" in attrs.get("class","").split():
                prices=json.loads(attrs.get("data-prices","{}"))
                if isinstance(prices,dict) and "rawalpindi" in prices:
                    self.prices.append(Decimal(str(prices["rawalpindi"])))
    if not re.search(r"LPG\s*\(Liquid Petroleum Gas\)",html,re.I) or not re.search(r"Rs\.\s*[\d,.]+/KG",html,re.I):
        return None
    doc=LPGCard()
    doc.feed(html)
    if not doc.prices or len(set(doc.prices))!=1 or not (0<doc.prices[0]<=1000000):
        return None
    return {"source":"PSO supplier listing","city":"Rawalpindi","value":str(doc.prices[0]),
            "unit":"Rs/kg","observedOn":today.isoformat(),"effectiveOn":None,
            "status":"undated; diagnostic only; no publication"}


def parse_pmd_new(html,today):
    """Parse PMD's server-rendered literal rows, never execute JavaScript.
    PMD documents H-8 airborne concentration in grains/m³:
    https://weather.gov.pk/rnd/page/80/pollen-reports
    """
    date=re.findall(r"""<div\b[^>]*\bid=["']lastUpdated["'][^>]*>\s*Last Updated:\s*([A-Za-z]+ \d{1,2}, \d{4})\s*</div>""",html,re.I)
    if len(date)!=1 or dt.datetime.strptime(date[0],"%B %d, %Y").date()!=today:
        return []
    # Restrict to initial data block, not JS rendering code or AJAX/month history.
    blocks=re.findall(r"const\s+initialRows\s*=\s*\(function\(\)\s*\{\s*const\s+rows\s*=\s*\[\s*\]\s*;\s*(.*?)\s*return\s+rows\s*;\s*\}\)\(\)\s*;",html,re.S)
    if len(blocks)!=1 or not re.search(r"Islamabad\s+Pollen\s+Count\s*\(Last\s+24\s+Hours\)",html,re.I):
        # The actual header sometimes has a markup tag around (Last 24 Hours).
        visible=" ".join(Page(re.sub(r"<script\b[^>]*>.*?</script>","",html,flags=re.I|re.S)).data)
        if len(blocks)!=1 or not re.search(r"Islamabad\s+Pollen\s+Count\s*\(Last\s+24\s+Hours\)",visible,re.I):
            return []
    # Exact literal schema, no dynamic expression and no H-8 null coercion.
    row_re=re.compile(r'''rows\.push\(\s*\{\s*type:\s*"([^"]+)",\s*'H-8':\s*"(\d+)",\s*'E-8':\s*(?:null|"\d+"),\s*'G-6':\s*(?:null|"\d+"),\s*'F-10':\s*(?:null|"\d+"),\s*category:\s*"(?:Absent|Low|Moderate|High|Very High)"\s*\}\s*\)\s*;''',re.S)
    rows=row_re.findall(blocks[0])
    if row_re.sub("",blocks[0]).strip() or len(rows)!=len(POLLEN_TYPES) or {r[0] for r in rows}!=POLLEN_TYPES:
        return []
    numbers=[int(r[1]) for r in rows]
    # The source UI hides stations when no nonzero measurements are present;
    # an all-zero hidden station is ambiguous, not an authoritative zero.
    if not any(numbers):
        return []
    return [reading("pollen_islamabad",str(sum(numbers)),today,today,PMD,PMD_NEW_URL,"H-8, Islamabad")]


def trusted_links(html, base):
    lowered=html.lower()
    if any(x in lowered for x in ["independent informational website", "not affiliated", "unofficial website"]):
        raise ValueError("source page identifies itself as independent/unofficial")
    page=Page(html)
    result=[]
    for href in page.links:
        url=urljoin(base,href)
        p=urlparse(url)
        if p.scheme!="https" or p.hostname not in OGRA_HOSTS or p.username:
            continue
        # Public price publications only; exclude unrelated district/pump PDFs and Platts.
        if not re.fullmatch(r"/(?:publication|price|prices|document)/\d+/download",p.path):
            continue
        if url not in result:
            result.append(url)
    return result[:12]


def collect(today):
    first=today.replace(day=1)
    portals=[
        ("official price portal", "https://price.ogra.org.pk/?"+urlencode({"date_from":first.isoformat(),"date_to":today.isoformat()}),
         lambda text,url,day: parse_fuel(text,url,day) + parse_lpg(text,url,day)),
        # OGRA legacy press/LPG URLs are not active sources: their page metadata says independent information.
        # Re-enable only after verifying actual authoritative publication and reviewing the allowlist.
    ]
    candidates=[]
    # Primary supplier facts for petrol/diesel, with separate source/keys from OGRA.
    try:
        if not robots_allowed(PSO_URL):
            raise ValueError("PSO robots rules do not permit this page")
        pso_html=fetch(PSO_URL,{"psopk.com"}).decode("utf-8",errors="replace")
        fuel=parse_pso_fuel(pso_html,today)
        print("PSO dated fuel pair:", "verified" if len(fuel)==2 else "not verified; no candidate")
        candidates.extend(fuel)
        lpg=parse_pso_lpg_observation(pso_html,today)
        if lpg:
            print("PSO LPG diagnostic:",json.dumps(lpg))
    except (ValueError,OSError,ArithmeticError) as exc:
        print(f"PSO: unavailable or unverified ({type(exc).__name__})")
    for label, url, parser in portals:
        try:
            html=fetch(url,OGRA_HOSTS).decode("utf-8",errors="replace")
            links=trusted_links(html,url)
            print(f"{label}: {len(links)} approved document links")
            for link in links:
                try:
                    pdf=fetch(link,OGRA_HOSTS)
                    if not pdf.startswith(b"%PDF-"):
                        continue
                    result=subprocess.run(["pdftotext","-layout","-","-"],input=pdf,capture_output=True,timeout=12,check=True)
                    candidates.extend(parser(result.stdout.decode("utf-8",errors="replace"),link,today))
                except (ValueError, OSError, subprocess.SubprocessError) as exc:
                    print(f"{label}: skipped document ({type(exc).__name__})")
        except (ValueError,OSError) as exc:
            print(f"{label}: unavailable or unverified ({type(exc).__name__})")
    try:
        if not robots_allowed(PMD_NEW_URL):
            raise ValueError("PMD robots rules do not permit this page")
        candidates.extend(parse_pmd_new(fetch(PMD_NEW_URL,{"weather.gov.pk"}).decode("utf-8",errors="replace"),today))
    except (ValueError,OSError,ArithmeticError) as exc:
        print(f"PMD pollen: unavailable or unverified ({type(exc).__name__})")
    # If multiple dated official documents disagree, do not choose a winner arbitrarily.
    output=[]
    for key in sorted({x["key"] for x in candidates}):
        group=[x for x in candidates if x["key"]==key]
        values={x["reading"]["value"] for x in group}
        if len(values)==1:
            output.append(group[0])
        else:
            print(f"{key}: conflicting official data; no update")
    # Never publish half a fuel pair or half an LPG pair.
    keys={x["key"] for x in output}
    for pair in ({"petrol_ex_depot","hsd_ex_depot"},{"petrol_pso_listed","hsd_pso_listed"},{"lpg_consumer_kg","lpg_consumer_cylinder"}):
        if len(keys & pair)==1:
            output=[x for x in output if x["key"] not in pair]
    # If an OGRA pair is available, prefer it; a differing PSO pair is a
    # distinct supplier observation and cannot be silently used as OGRA.
    if {"petrol_ex_depot","hsd_ex_depot"}.issubset({x["key"] for x in output}):
        output=[x for x in output if not x["key"].endswith("_pso_listed")]
    print("Verified candidates:", ", ".join(x["key"] for x in output) or "none; existing data untouched")
    return output


def main():
    p=argparse.ArgumentParser()
    p.add_argument("--send",action="store_true",help="Call staging API only; never accepts alternate host")
    p.add_argument("--apply",action="store_true",help="Enable staging writes; default dry-run")
    args=p.parse_args()
    entries=collect(dt.datetime.now(PKT).date())
    if not entries:
        print("No current verified source records. No write.")
        return
    if not args.send:
        print(json.dumps(entries,ensure_ascii=False,indent=2))
        return
    if args.apply and os.environ.get("PSO_PUBLICATION_APPROVED","").lower()!="true":
        if any(x["key"].endswith("_pso_listed") for x in entries):
            print("PSO publication not enabled; no supplier-price write")
            entries=[x for x in entries if not x["key"].endswith("_pso_listed")]
        if not entries:
            return
    token=os.environ.get("DAILY_UTILITY_IMPORT_TOKEN","")
    if len(token)<32:
        raise SystemExit("Staging importer token not configured; no write")
    data=json.dumps({"entries":entries,"dryRun":not args.apply}).encode()
    req=urllib.request.Request("https://snhub.runasp.net/api/daily-utilities/staging-import",data=data,
        headers={"Content-Type":"application/json","X-Daily-Utilities-Token":token})
    with urllib.request.build_opener(NoRedirect()).open(req,timeout=20) as response:
        print("Staging result:",response.read(10000).decode())


if __name__=="__main__":
    main()
