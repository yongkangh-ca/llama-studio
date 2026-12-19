# =====================================================================
#  web_pages: downloads pages for the model's "web search" and "open web
#  page" tools. The chat page can't do this itself, because browsers
#  don't let a page read other web sites.
#
#  Only public web sites: never this computer or your home network. Otherwise a
#  web page could trick the model into opening e.g. http://127.0.0.1:8787/api/quit,
#  or a router's settings page. Every redirect is checked again.
# =====================================================================

import http.client
import ipaddress
import re
import socket
import ssl
import zlib
from urllib.parse import quote, urlencode, urljoin, urlsplit

from app_config import HONEST_AGENT

TIMEOUT_SECONDS = 20
MAX_PAGE_BYTES = 5 * 1024 ** 2
MAX_REDIRECTS = 5

# The "User-Agent" tells a site what program is asking.
# Wikipedia's robot policy asks programs to say honestly who they are,
# and blocks requests that pretend to be a normal browser, so it gets the honest name.
BROWSER_AGENT = ('Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) '
                 'Chrome/131.0.0.0 Safari/537.36')

# Address ranges that are not the public internet, as "first address/prefix length"
# (the number after "/" says how many bits at the start must match)
NON_PUBLIC_NETWORKS = [ipaddress.ip_network(network) for network in (
    '0.0.0.0/8',        # "this network"
    '10.0.0.0/8',       # home and office networks
    '100.64.0.0/10',    # shared by internet providers; also VPNs like Tailscale
    '127.0.0.0/8',      # this computer
    '169.254.0.0/16',   # a device with no address from the router
    '172.16.0.0/12',    # home and office networks
    '192.0.0.0/24',     # reserved for special uses
    '192.168.0.0/16',   # home networks
    '198.18.0.0/15',    # reserved for testing networks
    '224.0.0.0/3',      # multicast, reserved and broadcast (224 and up)
    '::/128',           # "no address" (IPv6)
    '::1/128',          # this computer (IPv6)
    'fc00::/7',         # home and office networks (IPv6)
    'fe80::/10',        # the local network only (IPv6)
    'fec0::/10',        # old local network addresses (IPv6)
    'ff00::/8',         # multicast (IPv6)
)]


class WebPageError(Exception):
    """A problem the model should read, e.g. "Could not find the site"."""


# ---------- Only public web sites ----------

def is_non_public(address_text):
    """True when the address is inside one of the networks above."""
    address = ipaddress.ip_address(address_text.split('%')[0])   # "fe80::1%eth0": without the network card
    # "::ffff:127.0.0.1" is an IPv4 address written as IPv6: check it as IPv4
    if address.version == 6 and address.ipv4_mapped:
        address = address.ipv4_mapped
    return any(address.version == network.version and address in network for network in NON_PUBLIC_NETWORKS)


def check_public_url(url):
    """Checks that a web address is a public site. Returns the IP address that was checked."""
    try:
        parts = urlsplit(url)
        host, port = parts.hostname, parts.port
    except ValueError:
        host, parts, port = None, None, None
    if not host or parts.scheme not in ('http', 'https'):
        raise WebPageError(f'Not a web address (it must start with http:// or https://): {url}')
    try:
        found = socket.getaddrinfo(host, port or 443, type=socket.SOCK_STREAM)
    except (OSError, UnicodeError):
        raise WebPageError(f'Could not find the site {host}') from None

    addresses = [entry[4][0] for entry in found]
    # Every address must be public: the site could use any of them
    if not addresses or any(is_non_public(address) for address in addresses):
        raise WebPageError(f'Only public web sites can be opened, not addresses on this computer or network: {url}')
    return addresses[0]


# A site's name could point to a public address when it is checked and to a home
# address a moment later ("DNS rebinding"). So the connection goes straight to the
# IP address that was checked. For https the certificate is still compared with the
# site's name.
def open_connection(url, checked_ip):
    parts = urlsplit(url)
    is_https = parts.scheme == 'https'
    port = parts.port or (443 if is_https else 80)
    connection = http.client.HTTPConnection(parts.hostname, port, timeout=TIMEOUT_SECONDS)
    connection.sock = socket.create_connection((checked_ip, port), timeout=TIMEOUT_SECONDS)
    if is_https:
        safe_connections = ssl.create_default_context()
        connection.sock = safe_connections.wrap_socket(connection.sock, server_hostname=parts.hostname)
        connection.default_port = 443   # so "Host:" has no ":443" in it
    return connection


# ---------- Downloading ----------

def get_web_page(url, form=None):
    """Downloads a page and returns { status, url, type, html }, or { error }.
    "form" (optional) is sent as a form, like pressing "Search" on a web page."""
    try:
        return _download(str(url or ''), form)
    except WebPageError as error:
        return {'error': str(error)}
    except TimeoutError:
        return {'error': 'The site took too long to answer'}
    except (OSError, http.client.HTTPException, zlib.error) as error:
        return {'error': f'Could not open the page: {error}'}


def _download(url, form):
    for _ in range(MAX_REDIRECTS):
        url = _tidy_url(url)
        connection = open_connection(url, check_public_url(url))
        try:
            response = _send_request(connection, url, form)
            # Redirect: go to the new address (as a normal GET) and check it again
            location = response.getheader('Location')
            if 300 <= response.status < 400 and location:
                url, form = urljoin(url, location), None
                continue
            return _read_page(response, url)
        finally:
            connection.close()
    raise WebPageError('Too many redirects')


def _tidy_url(url):
    """Characters that may not be in a request (spaces, Chinese) become %20 and the like."""
    return quote(url.split('#')[0], safe="%/:=&?~+!$,;'@()*[]")


def _send_request(connection, url, form):
    parts = urlsplit(url)
    target = (parts.path or '/') + (f'?{parts.query}' if parts.query else '')
    headers = {'User-Agent': _user_agent(parts.hostname), 'Accept-Encoding': 'gzip, deflate',
               'Accept': 'text/html,application/xhtml+xml,application/json,text/*;q=0.9,*/*;q=0.5'}
    if form:
        headers['Content-Type'] = 'application/x-www-form-urlencoded'
        connection.request('POST', target, urlencode(form), headers)
    else:
        connection.request('GET', target, headers=headers)
    return connection.getresponse()


def _user_agent(host):
    is_wikipedia = host.endswith(('.wikipedia.org', '.wikimedia.org'))
    return HONEST_AGENT if is_wikipedia else BROWSER_AGENT


def _read_page(response, url):
    # Only text-like pages are useful to the model
    content_type = response.headers.get_content_type() if response.getheader('Content-Type') else ''
    page = {'status': response.status, 'url': url, 'type': content_type, 'html': ''}
    if content_type and not re.search('html|text|xml|json', content_type):
        return page
    content = _read_limited(response)

    # Turn the bytes into text using the page's character set (UTF-8 if unknown)
    charset = response.headers.get_content_charset()
    if not charset:
        named_in_page = re.search(rb'<meta[^>]+charset=["\']?([\w-]+)', content[:4096], re.IGNORECASE)
        charset = named_in_page[1].decode('ascii') if named_in_page else 'utf-8'
    try:
        page['html'] = content.decode(charset, errors='replace')
    except LookupError:   # a character set Python does not know
        page['html'] = content.decode('utf-8', errors='replace')
    return page


def _read_limited(response):
    """Reads and unpacks the page, and stops when it gets too big (also after unpacking)."""
    encoding = (response.getheader('Content-Encoding') or '').lower()
    unpacker = None
    if encoding in ('gzip', 'deflate'):
        unpacker = zlib.decompressobj(zlib.MAX_WBITS | 32)   # 32: finds out by itself which of the two it is
    content = b''
    while piece := response.read(64 * 1024):
        content += unpacker.decompress(piece, MAX_PAGE_BYTES) if unpacker else piece
        if len(content) > MAX_PAGE_BYTES:
            raise WebPageError('This page is too big to open')
    return content
