import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
plt.rcParams.update({'font.size':7,'pdf.fonttype':42,'axes.edgecolor':'#999999','xtick.labelsize':6.4,'text.color':'#181d24','axes.spines.top':False,'axes.spines.left':False,'axes.spines.right':False})
blue,orange,green='#2278cb','#cd531d','#007e70'
def base(h,lim,ticks):
 global f,a
 f=plt.figure(figsize=(3.5,h))
 a=f.add_axes([.32,.22,.635,.73])
 a.set_xlim(*lim);a.set_xticks(ticks);a.set_yticks([])
 a.grid(axis='x',color='#e0e5e9',linewidth=.5);a.tick_params(axis='x',length=2)
def name(y,s):a.text(-.034,y,s,ha='right',va='center',transform=a.get_yaxis_transform())
def save(s):
 f.savefig('figs/'+s+'.pdf',bbox_inches='tight',pad_inches=.035)
base(1.34,(0,1400),[0,350,700,1050,1400])
a.set_ylim(-.48,4.52)
for y,n,l,r,col in [(4,'Leitura · portátil',991,1000,blue),(3,'Leitura · ACI',1289,1348,orange),(2,'Escrita · portátil',930,954,blue),(1,'Escrita · ACI',72,83,orange),(0,'Mista · ACI',387,387,orange)]:
 name(y,n);a.plot([l,r],[y,y],color=col,lw=3.8,marker='|' if r!=l else 'o',ms=5)
 a.text(l-48 if l>700 else r+48,y,str(l)+'–'+str(r) if l!=r else str(l),color=col,ha='right' if l>700 else 'left',va='center',weight='bold')
a.set_xlabel('Débito direto (MiB/s)',labelpad=1)
save('iozone_ops')
base(1.05,(-26,2),[-25,-20,-15,-10,-5,0]);a.set_ylim(-.6,1.65)
a.axvline(0,color='#86919f',ls='--',lw=.8)
for y,n,x in [(1,'Mem. sysbench',-14),(0,'Leitura direta',-5)]:
 name(y,n)
 if y:a.errorbar(x,y,xerr=10,fmt='o',ms=4,color=blue,capsize=3)
 else:a.plot(x,y,'o',color=green,ms=4)
 a.text(x,y+.22,'−14% (IC 95% de −24 a −4%)' if y else '−5%',ha='center',fontsize=6.3)
a.set_xlabel('Diferença face ao Docker no anfitrião (%)',labelpad=1)
save('vm_aninhada')
base(1.1,(0,4),[0,1,2,3,4]);a.set_ylim(-.58,1.58)
for y,n,x,l,r,col in [(1,'Nova tarefa',3.72,3.63,3.77,blue),(0,'Sem serviço',2.56,2.38,2.75,orange)]:
 name(y,n);a.plot([l,r],[y,y],lw=1.6,marker='|',ms=7,color=col);a.plot(x,y,'o',color=col,ms=4.5)
 a.text(l-.12,y,('3,72  [3,63–3,77]' if y else '2,56  [2,38–2,75]'),ha='right',va='center',color=col,weight='bold',fontsize=6.6)
a.set_xlabel('Tempo (s)',labelpad=1)
save('migracao')
