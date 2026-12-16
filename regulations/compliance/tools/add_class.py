import json,collections
from openpyxl import load_workbook
from openpyxl.styles import Font, PatternFill, Alignment
from openpyxl.utils import get_column_letter
P='/mnt/project-files/analiz/el-kitabi-uyum/El_Kitabi_Mevzuat_Uyum_Kontrolu.xlsx'
wb=load_workbook(P)
allr=json.load(open('classified.json'))
LBL={'uygulanmaz':'1 Operasyon gereği uygulanmaz','konu_var_atifsiz':'2 El kitabında konu var, atıf yok','eksik':'3 Gerçekten eksik','idari':'İdari (el kitabı konusu değil)'}
ORD={'eksik':0,'konu_var_atifsiz':1,'uygulanmaz':2,'idari':3}
H=Font(bold=True,color='FFFFFF'); HF=PatternFill('solid',fgColor='1F4E78')
FILL={'eksik':'F8CBAD','konu_var_atifsiz':'FFF2CC','uygulanmaz':'E7E6E6','idari':'DDEBF7'}
def sheet(title,headers,data,widths,cats):
    if title in wb.sheetnames: del wb[title]
    ws=wb.create_sheet(title,index=wb.sheetnames.index('4b Atıfsız AMC-GM'))
    ws.append(headers)
    for i in range(1,len(headers)+1): c=ws.cell(1,i); c.font=H; c.fill=HF
    for k,(row,cat) in enumerate(zip(data,cats)):
        ws.append(row)
        for i in range(1,len(headers)+1):
            c=ws.cell(k+2,i); c.fill=PatternFill('solid',fgColor=FILL[cat]); c.alignment=Alignment(wrap_text=True,vertical='top')
    for i,w in enumerate(widths,1): ws.column_dimensions[get_column_letter(i)].width=w
    ws.freeze_panes='A2'; ws.auto_filter.ref=ws.dimensions
def tgt(r):
    return 'OM-B' if r.get('omb') else r['target']
rows=sorted(allr,key=lambda r:(ORD[r['category']],not r.get('omb'),r['target'],r['doc'],r['ref']))
hdr=['Sınıf','OM-B konusu','Belge','Ref','Konu (başlık)','Gereklilik özeti','Nerede var / nereye eklenmeli','Gerekçe','İlk hedef önerisi']
W=[30,10,16,20,30,60,45,45,26]
mk=lambda r:[LBL[r['category']],'Evet' if r.get('omb') else '',r['doc'],r['ref'],r['heading'],r['text'][:300],r.get('where',''),r.get('reason',''),r['target']]
eks=[r for r in rows if r['category']=='eksik']
sheet('4c Gerçekten eksik',hdr,[mk(r) for r in eks],W,[r['category'] for r in eks])
sheet('4a Atıfsız sınıflandırma',hdr,[mk(r) for r in rows],W,[r['category'] for r in rows])
# summary block
ws=wb['Özet']
ws.append([]); ws.append(['Atıfsız 1.064 ulusal/IR madde — sınıflandırma (sayfa 4a, eksikler 4c)','Adet','Bunun OM-B konusu olanı'])
c=collections.Counter(r['category'] for r in allr); o=collections.Counter(r['category'] for r in allr if r.get('omb'))
for k in ['eksik','konu_var_atifsiz','uygulanmaz','idari']: ws.append([LBL[k],c[k],o.get(k,0)])
ws.append(['Gerçekten eksiklerin hedefi', ', '.join(f'{a}: {b}' for a,b in collections.Counter(('OM-B' if r.get('omb') else r['target'].split(' ')[0]) for r in eks).most_common())])
wb.save(P)
print(c,o)
