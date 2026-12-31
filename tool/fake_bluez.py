"""Nagemaakte BlueZ met een Fichero 6181, voor de test van link_linux.dart."""
import asyncio, sys
from dbus_next.aio import MessageBus
from dbus_next import BusType, Message, MessageType, Variant
A='/org/bluez/hci0'; D=A+'/dev_AA_BB'; O=A+'/dev_CC_DD'; S=D+'/service0001'
W,R,F=S+'/char2',S+'/char1',S+'/char3'
u=lambda n:f'0000{n}-0000-1000-8000-00805f9b34fb'
P='org.freedesktop.DBus.Properties'; C='org.bluez.GattCharacteristic1'; V='org.bluez.Device1'
state=dict(scan=False,conn=False,res=False,left=0,got=0,out=0,filter=None)
async def main():
    bus=await MessageBus(bus_type=BusType.SYSTEM).connect(); await bus.request_name('org.bluez')
    def sig(path,iface,vals): bus.send(Message.new_signal(path,P,'PropertiesChanged','sa{sv}as',[iface,vals,[]]))
    def say(path,b): sig(path,C,{'Value':Variant('ay',bytes(b))})
    def dev(): return {V:{'Name':Variant('s','FICHERO_6181_BLE'),'Alias':Variant('s','FICHERO_6181_BLE'),'Connected':Variant('b',state['conn']),'ServicesResolved':Variant('b',state['res'])}}
    def tree():
        t={A:{'org.bluez.Adapter1':{'Powered':Variant('b',True)}},
           O:{V:{'Name':Variant('s','FICHERO_6181'),'Connected':Variant('b',False),'ServicesResolved':Variant('b',False)}}}
        if state['scan'] or state['conn']: t[D]=dev()
        if state['res']:
            for p,n in((W,'ff02'),(R,'ff01'),(F,'ff03')): t[p]={C:{'UUID':Variant('s',u(n)),'MTU':Variant('q',247)}}
        return t
    def data(b):
        state['out']+=1; assert state['out']<=7,'te veel pakketten'
        if state['left']>0:
            state['left']-=len(b); state['got']+=len(b)
            if state['left']==0: print('BEELD',state['got'],flush=True)
        elif b[:3]==b'\x1dv0':
            rows=b[6]|b[7]<<8; state['left']=(b[4]|b[5]<<8)*rows+8-len(b); state['got']=len(b); print('KOP',b[4],rows,'pakket',len(b),flush=True)
        else:
            print('CMD',b.hex(),flush=True)
            ans={b'\x10\xff\x20\xf1':b'1.0.7',b'\x10\xff\x50\xf1':b'\x00\x4d',b'\x10\xff\x40':b'\x00',b'\x10\xff\x13':b'\x00\x14',b'\x10\xff\xfe\x45':b'\xaa'}.get(b) or (b'OK' if b[:3] in(b'\x10\xff\x10',b'\x10\xff\x12') else None)
            if ans: say(R,ans)
        state['out']-=1; say(F,[1,1])
    def h(m):
        if m.message_type!=MessageType.METHOD_CALL or m.path is None: return
        k=m.member; r=lambda s='',b=[]:Message.new_method_return(m,s,b)
        if k=='GetManagedObjects': return r('a{oa{sa{sv}}}',[tree()])
        if k=='SetDiscoveryFilter': state['filter']=m.body[0]['Transport'].value; print('FILTER',state['filter'],flush=True); return r()
        if k=='StartDiscovery':
            state['scan']=True
            bus.send(Message.new_signal('/','org.freedesktop.DBus.ObjectManager','InterfacesAdded','oa{sa{sv}}',[D,dev()])); return r()
        if k=='StopDiscovery': state['scan']=False; return r()
        if k=='Connect':
            assert m.path==D; state['conn']=True; sig(D,V,{'Connected':Variant('b',True)})
            def res(): state['res']=True; sig(D,V,{'ServicesResolved':Variant('b',True)})
            asyncio.get_event_loop().call_later(.3,res); return r()
        if k=='Get': return r('v',[dev()[V].get(m.body[1],Variant('b',False))])
        if k=='StartNotify':
            if m.path==F: say(F,[2,185,0]); say(F,[1,4]); say(F,[1,3])   # snel achter elkaar
            return r()
        if k=='WriteValue':
            assert m.body[1]['type'].value=='command'; data(bytes(m.body[0])); return r()
        if k=='Disconnect': state.update(conn=False,res=False); sig(D,V,{'Connected':Variant('b',False)}); return r()
    bus.add_message_handler(h); print('KLAAR',flush=True); await asyncio.sleep(120)
asyncio.run(main())
