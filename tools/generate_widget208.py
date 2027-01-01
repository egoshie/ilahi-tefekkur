"""Build the additional iOS-only catalog. Verse text is never abbreviated or composed."""
import gzip
import json
import sys
from pathlib import Path
from generate_hourly_verse_catalog import ROOT, names

# Original supplications. Each line is a self-contained prayer, not a quotation.
# Pair the first and second petitions in different orders across hours and days.
opening = """
Rabbim, bize umut ver.|Lord, give us hope.|ربّ هب لنا الأمل.
Allah’ım, beni dinle.|God, hear me.|اللهم اسمعني.
Rabbim, yurdumu koru.|Lord, guard my home.|ربّ احفظ وطني.
Allah’ım, gücümü artır.|God, give me strength.|اللهم زدني قوة.
Rabbim, beni bağışla.|Lord, pardon me.|ربّ اعف عني.
Allah’ım, kalbimi ferahlat.|God, ease my heart.|اللهم اشرح صدري.
Rabbim, bana sabır ver.|Lord, grant me patience.|ربّ ارزقني الصبر.
Allah’ım, evimize huzur ver.|God, bring peace to our home.|اللهم أنزل السكينة في بيتنا.
Rabbim, bizi iyiliğe yönelt.|Lord, guide us to goodness.|ربّ اهدنا إلى الخير.
Allah’ım, hastalara şifa ver.|God, heal those who are ill.|اللهم اشف المرضى.
Rabbim, dualarımızı kabul et.|Lord, accept our prayers.|ربّ تقبّل دعاءنا.
Allah’ım, yolumu aydınlat.|God, light my path.|اللهم أنر دربي.
Rabbim, bizi affet.|Lord, forgive us.|ربّ اغفر لنا.
Allah’ım, rızkımıza bereket ver.|God, bless our sustenance.|اللهم بارك في رزقنا.
Rabbim, ilmimi artır.|Lord, increase my knowledge.|ربّ زدني علمًا.
Allah’ım, ailemi koru.|God, protect my family.|اللهم احفظ أسرتي.
Rabbim, gönlümü temizle.|Lord, purify my heart.|ربّ طهّر قلبي.
Allah’ım, umudumu tazele.|God, renew my hope.|اللهم جدّد أملي.
Rabbim, dilimi doğruya alıştır.|Lord, help me speak the truth.|ربّ عوّد لساني على الصدق.
Allah’ım, işlerimi kolaylaştır.|God, ease my tasks.|اللهم يسّر أمري.
Rabbim, bana hikmet ver.|Lord, grant me wisdom.|ربّ ارزقني الحكمة.
Allah’ım, niyetimi güzelleştir.|God, purify my intentions.|اللهم أصلح نيّتي.
Rabbim, yolcuları esirge.|Lord, keep travellers safe.|ربّ احفظ المسافرين.
Allah’ım, dertlilere deva ver.|God, relieve those in distress.|اللهم فرّج همّ المهمومين.
"""
closing = """
Bizi merhametli kıl.|Make us compassionate.|اجعلنا من الرحماء.
Sevdiklerimize afiyet ver.|Grant our loved ones well-being.|ارزق أحبتنا العافية.
Bizi şükredenlerden eyle.|Make us grateful.|اجعلنا من الشاكرين.
Günümüzü hayırlı kıl.|Fill our day with goodness.|اجعل يومنا خيرًا.
Bize güzel ahlak nasip et.|Grant us good character.|ارزقنا حسن الخلق.
Kırgın gönülleri barıştır.|Reconcile wounded hearts.|ألّف بين القلوب.
Bizi kibirden uzak tut.|Keep us free from pride.|أبعد عنّا الكبر.
Bize doğruyu göster.|Show us what is right.|أرنا الحقّ.
Bizi cömert kıl.|Make us generous.|اجعلنا كرماء.
Bize hayırlı kapılar aç.|Open doors of goodness for us.|افتح لنا أبواب الخير.
Hatalarımızı düzeltmeyi nasip et.|Help us mend our mistakes.|أعنّا على إصلاح أخطائنا.
Sözümüze nezaket kat.|Bring kindness to our words.|زيّن كلامنا باللطف.
Bizi kötülükten koru.|Shelter us from harm.|احفظنا من الشرّ.
Zor günlerde bize güç ver.|Give us strength in hard times.|قوّنا عند الشدائد.
Bizi adaletten ayırma.|Keep us just.|ثبّتنا على العدل.
Bize paylaşmayı sevdir.|Help us love sharing.|حبّب إلينا العطاء.
Bizi affedenlerden eyle.|Help us forgive others.|اجعلنا من العافين.
"""

micro = """
Bize umut ver|Give us hope|هب لنا الأمل
Beni dinle|Hear me|اسمعني
Yurdumu koru|Guard my home|احفظ وطني
Güç ver|Strengthen me|قوّني
Beni bağışla|Pardon me|اعف عني
Ferahlat|Comfort me|اشرح صدري
Sabır ver|Give patience|صبّرني
Huzur ver|Give peace|أنزل السكينة
Yol göster|Guide us|اهدنا
Şifa ver|Heal the sick|اشف مرضانا
Kabul et|Hear us|تقبّل منا
Işık ver|Light my way|أنر دربي
Bizi affet|Forgive us|اغفر لنا
Bereket ver|Bless us|بارك لنا
İlmimi artır|Teach me|زدني علمًا
Ailemi koru|Guard my kin|احفظ أسرتي
Kalbimi arıt|Cleanse me|طهّر قلبي
Umut ver|Give hope|جدّد أملي
Doğru söylet|Guide my words|سدّد قولي
Kolaylaştır|Give ease|يسّر أمري
Hikmet ver|Give wisdom|هب لي حكمة
Niyetimi arıt|Guide my will|أصلح نيّتي
Yolcuyu koru|Keep us safe|احفظ المسافر
Derman ver|Bring relief|فرّج همّنا
"""

def build():
    titles = [names(*pair) for pair in [('lib/core/services/offline_sacred_repository.dart','kSurahNamesTr'),
        ('lib/l10n/readings.dart','surahNamesEn'), ('lib/l10n/readings.dart','surahNamesAr')]]
    with gzip.open(ROOT / 'assets/scripture/quran.json.gz') as stream:
        raw = {f'{s}:{v}': (ar,tr,en) for s,v,_,_,ar,tr,en,_ in json.load(stream)}
    previous = json.loads((ROOT / 'assets/data/hourly_verses.json').read_text())
    keys = {row['ayahKey'] for row in previous['verses']}
    verses = []
    for key in (ROOT / 'tools/widget208_refs.txt').read_text().split():
        assert key not in keys
        keys.add(key)
        ar, tr, en = raw[key]
        assert max(len(tr), len(en)) <= 105
        s = int(key.split(':')[0])
        refs = [lang[s-1]+' '+key for lang in titles]
        verses.append(dict(ayahKey=key, arabicShort=ar,turkishShort=tr, englishShort=en,
            reference=refs[0],referenceEn=refs[1],referenceAr=refs[2]))
    a,b = [[x.split('|') for x in lines.strip().splitlines()] for lines in (opening,closing)]
    tiny = [line.split('|') for line in micro.strip().splitlines()]
    assert len(tiny)==len(a)==24 and len(b)==17
    prayers = [dict(compact=tiny[i%24],short=a[i%24], end=b[i%17]) for i in range(24*17)]
    for lang in range(3):
        texts = [p['short'][lang]+' '+p['end'][lang] for p in prayers]
        assert max(map(len,texts)) < 80 and len(set(texts)) == len(prayers)
    assert len(verses) >= 200
    return dict(source=previous['source'],verses=verses,prayers=prayers)

if __name__ == '__main__':
    catalog = build()
    dest = ROOT / 'ios/HuzurWidget/widget208.json'
    data = json.dumps(catalog,ensure_ascii=False,indent=1)+'\n'
    if '--check' in sys.argv:
        assert dest.read_text()==data
    else:
        dest.write_text(data)
    print(len(catalog['verses']), 'additional verses,', len(catalog['prayers']), 'original prayer pairs')
