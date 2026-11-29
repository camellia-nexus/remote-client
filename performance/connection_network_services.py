"""Local STUN and TLS termination for the isolated connection lab."""

import asyncio
import ipaddress
import ssl
import struct
import sys


ADDRESS = "198.18.0.1"
STUN_COOKIE = 0x2112A442


class Stun(asyncio.DatagramProtocol):
    def connection_made(self, transport):
        self.transport = transport

    def datagram_received(self, packet, peer):
        if len(packet) < 20 or struct.unpack_from("!HHI", packet) != (1, len(packet) - 20, STUN_COOKIE):
            return
        address, port = peer
        mapped = struct.pack(
            "!HHBBHI", 0x0020, 8, 0, 1, port ^ (STUN_COOKIE >> 16),
            int(ipaddress.IPv4Address(address)) ^ STUN_COOKIE,
        )
        reply = struct.pack("!HHI", 0x0101, len(mapped), STUN_COOKIE) + packet[8:20] + mapped
        self.transport.sendto(reply, peer)


async def copy(source, destination):
    while data := await source.read(65536):
        destination.write(data)
        await destination.drain()


async def proxy(peer_reader, peer_writer):
    backend = None
    try:
        request = await asyncio.wait_for(peer_reader.readuntil(b"\r\n\r\n"), timeout=5)
        path = request.split(b" ", 2)[1]
        port = {b"/ws/id": 21118, b"/ws/relay": 21119}.get(path)
        if port is None:
            return
        reader, backend = await asyncio.open_connection(ADDRESS, port)
        backend.write(request)
        await backend.drain()
        tasks = (
            asyncio.create_task(copy(peer_reader, backend)),
            asyncio.create_task(copy(reader, peer_writer)),
        )
        _, remaining = await asyncio.wait(tasks, return_when=asyncio.FIRST_COMPLETED)
        for task in remaining:
            task.cancel()
        await asyncio.gather(*tasks, return_exceptions=True)
    except (OSError, TimeoutError, asyncio.IncompleteReadError):
        pass
    finally:
        if backend is not None:
            backend.close()
        peer_writer.close()


async def main(certificates):
    loop = asyncio.get_running_loop()
    stun_servers = []
    for port in (19302, 3478):
        server, _ = await loop.create_datagram_endpoint(Stun, local_addr=(ADDRESS, port))
        stun_servers.append(server)
    if certificates:
        tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        tls.load_cert_chain(*certificates)
        server = await asyncio.start_server(proxy, ADDRESS, 443, ssl=tls)
        async with server:
            await server.serve_forever()
    else:
        await asyncio.Future()


if __name__ == "__main__":
    asyncio.run(main(sys.argv[1:]))
