import base64
import ipaddress
import socket
import struct
import time

SOCKS_PORT = 39081
HTTP_PORT = 39082
TARGET_PORT = 39083
USERNAME = "socksdeck-test"
PASSWORD = "SocksDeck-Integration-Password-42"


def wait_for_port(port: int) -> None:
    deadline = time.monotonic() + 15
    while time.monotonic() < deadline:
        try:
            with socket.create_connection(("127.0.0.1", port), timeout=1):
                return
        except OSError:
            time.sleep(0.2)
    raise AssertionError(f"proxy listener {port} did not start")


def recv_exact(sock: socket.socket, count: int) -> bytes:
    result = bytearray()
    while len(result) < count:
        chunk = sock.recv(count - len(result))
        if not chunk:
            raise AssertionError("proxy closed the connection before the protocol response")
        result.extend(chunk)
    return bytes(result)


def socks_auth(connect: bool, password: str) -> None:
    with socket.create_connection(("127.0.0.1", SOCKS_PORT), timeout=5) as sock:
        sock.settimeout(5)
        sock.sendall(b"\x05\x01\x02")
        assert recv_exact(sock, 2) == b"\x05\x02", "SOCKS5 did not require username/password"
        user = USERNAME.encode()
        secret = password.encode()
        sock.sendall(b"\x01" + bytes([len(user)]) + user + bytes([len(secret)]) + secret)
        auth_result = recv_exact(sock, 2)
        if not connect:
            assert auth_result == b"\x01\x01", f"wrong SOCKS password unexpectedly accepted: {auth_result!r}"
            return
        assert auth_result == b"\x01\x00", f"valid SOCKS credentials rejected: {auth_result!r}"
        target = ipaddress.ip_address("127.0.0.1").packed
        sock.sendall(b"\x05\x01\x00\x01" + target + struct.pack("!H", TARGET_PORT))
        header = recv_exact(sock, 4)
        assert header[0] == 5 and header[1] == 0, f"SOCKS5 CONNECT failed: {header!r}"
        address_length = 4 if header[3] == 1 else 16 if header[3] == 4 else recv_exact(sock, 1)[0]
        recv_exact(sock, address_length + 2)


def http_connect(password: str, expected_status: int) -> None:
    credentials = base64.b64encode(f"{USERNAME}:{password}".encode()).decode()
    request = (
        f"CONNECT 127.0.0.1:{TARGET_PORT} HTTP/1.1\r\n"
        f"Host: 127.0.0.1:{TARGET_PORT}\r\n"
        f"Proxy-Authorization: Basic {credentials}\r\n\r\n"
    ).encode()
    with socket.create_connection(("127.0.0.1", HTTP_PORT), timeout=5) as sock:
        sock.settimeout(5)
        sock.sendall(request)
        response = bytearray()
        while b"\r\n\r\n" not in response and len(response) < 8192:
            chunk = sock.recv(1024)
            if not chunk:
                break
            response.extend(chunk)
        status_line = bytes(response).split(b"\r\n", 1)[0]
        assert str(expected_status).encode() in status_line, (
            f"expected HTTP {expected_status}, received {status_line!r}"
        )


wait_for_port(TARGET_PORT)
wait_for_port(SOCKS_PORT)
wait_for_port(HTTP_PORT)
socks_auth(connect=True, password=PASSWORD)
socks_auth(connect=False, password="Wrong-Password-123")
http_connect(PASSWORD, 200)
http_connect("Wrong-Password-123", 407)
