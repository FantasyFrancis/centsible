#!/usr/bin/env python3
"""只讓同一個子網域（和本機）連進來的下載頁伺服器。

用法：python3 tool/serve_lan.py [資料夾] [port]
預設資料夾 ~/小記帳-安裝檔、port 8000，子網域自動抓 192.168.x.x/24 這種區網位址。
其他來源的連線一律回 403。
"""
import functools
import http.server
import ipaddress
import os
import socket
import subprocess
import sys


def lan_network():
    out = subprocess.run(['ip', '-4', '-o', 'addr', 'show'],
                         capture_output=True, text=True, check=True).stdout
    for line in out.splitlines():
        cidr = line.split()[3]
        iface = ipaddress.ip_interface(cidr)
        if iface.ip.is_private and not iface.ip.is_loopback:
            return iface
    sys.exit('找不到區網位址')


def main():
    folder = os.path.expanduser(sys.argv[1] if len(sys.argv) > 1 else '~/小記帳-安裝檔')
    port = int(sys.argv[2]) if len(sys.argv) > 2 else 8000
    iface = lan_network()
    allowed = [iface.network, ipaddress.ip_network('127.0.0.0/8')]

    class Handler(http.server.SimpleHTTPRequestHandler):
        def _allowed(self):
            ip = ipaddress.ip_address(self.client_address[0])
            return any(ip in n for n in allowed)

        def handle_one_request(self):
            if not self._allowed():
                self.log_message('拒絕 %s（不在 %s）', self.client_address[0], iface.network)
                try:
                    self.connection.sendall(b'HTTP/1.0 403 Forbidden\r\nContent-Length: 0\r\n\r\n')
                finally:
                    self.close_connection = True
                return
            super().handle_one_request()

    handler = functools.partial(Handler, directory=folder)
    server = http.server.ThreadingHTTPServer((str(iface.ip), port), handler)
    print(f'只開放 {iface.network}：http://{iface.ip}:{port}/  （資料夾 {folder}，Ctrl+C 關掉）', flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == '__main__':
    main()
