# 测试用的假 StatusNotifierWatcher：让 fcitx5 的托盘模块注册，把它的服务名写到文件里（参数）
import sys, dbus, dbus.service, dbus.mainloop.glib
from gi.repository import GLib

dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
out = sys.argv[1]
IFACE = 'org.kde.StatusNotifierWatcher'

class Watcher(dbus.service.Object):
    @dbus.service.method(IFACE, in_signature='s', out_signature='', sender_keyword='sender')
    def RegisterStatusNotifierItem(self, service, sender=None):
        open(out, 'w').write(service if service.startswith('org.') or service.startswith(':') else sender)

    @dbus.service.method(IFACE, in_signature='s', out_signature='')
    def RegisterStatusNotifierHost(self, service):
        pass

    @dbus.service.method(dbus.PROPERTIES_IFACE, in_signature='ss', out_signature='v')
    def Get(self, iface, prop):
        return self.GetAll(iface)[prop]

    @dbus.service.method(dbus.PROPERTIES_IFACE, in_signature='s', out_signature='a{sv}')
    def GetAll(self, iface):
        return {'IsStatusNotifierHostRegistered': True, 'ProtocolVersion': dbus.Int32(0),
                'RegisteredStatusNotifierItems': dbus.Array([], signature='s')}

bus = dbus.SessionBus()
name = dbus.service.BusName(IFACE, bus)
Watcher(bus, '/StatusNotifierWatcher')
GLib.MainLoop().run()
