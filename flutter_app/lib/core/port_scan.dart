import 'dart:async';
import 'dart:io';

/// "1-65535", "22,80,443", "1-1024,3389" -> sorted unique ports.
/// Returns null when any part is not a valid port or range.
List<int>? parsePorts(String text) {
  final out = <int>{};
  for (final raw in text.split(',')) {
    final part = raw.trim();
    if (part.isEmpty) continue;
    final dash = part.indexOf('-');
    final a = int.tryParse(dash < 0 ? part : part.substring(0, dash).trim());
    final b = dash < 0 ? a : int.tryParse(part.substring(dash + 1).trim());
    if (a == null || b == null || a < 1 || b > 65535 || a > b) return null;
    for (var p = a; p <= b; p++) {
      out.add(p);
    }
  }
  return out.isEmpty ? null : (out.toList()..sort());
}

/// Well-known services, only to label the open ports in the result.
const Map<int, String> kPortService = {
  20: 'FTP data', 21: 'FTP', 22: 'SSH', 23: 'Telnet', 25: 'SMTP', 53: 'DNS',
  67: 'DHCP', 69: 'TFTP', 80: 'HTTP', 88: 'Kerberos', 110: 'POP3', 111: 'RPC',
  123: 'NTP', 135: 'MS RPC', 137: 'NetBIOS', 139: 'NetBIOS/SMB', 143: 'IMAP',
  161: 'SNMP', 179: 'BGP', 389: 'LDAP', 443: 'HTTPS', 445: 'SMB', 465: 'SMTPS',
  514: 'Syslog', 515: 'LPD', 587: 'SMTP submit', 631: 'IPP', 636: 'LDAPS',
  873: 'rsync', 902: 'VMware', 993: 'IMAPS', 995: 'POP3S', 1080: 'SOCKS',
  1433: 'MS SQL', 1521: 'Oracle', 1723: 'PPTP', 1883: 'MQTT', 2049: 'NFS',
  2222: 'SSH alt', 3000: 'Web dev', 3268: 'LDAP GC', 3306: 'MySQL',
  3389: 'RDP', 5060: 'SIP', 5432: 'PostgreSQL', 5900: 'VNC', 5985: 'WinRM',
  5986: 'WinRM HTTPS', 6379: 'Redis', 8000: 'HTTP alt', 8006: 'Proxmox',
  8080: 'HTTP proxy', 8443: 'HTTPS alt', 8888: 'HTTP alt', 9100: 'Printer',
  9200: 'Elasticsearch', 9443: 'HTTPS alt', 10000: 'Webmin', 27017: 'MongoDB',
};

/// Connect timeout for a target that answered ping in [rttMs] (null: no
/// answer). An open port answers within about one round trip, so waiting
/// longer only slows the scan: Windows keeps retrying closed ports for ~1 s.
Duration scanTimeout(num? rttMs) => Duration(
    milliseconds: rttMs == null ? 600 : (rttMs * 3 + 150).clamp(200, 1500).round());

// Windows socket errors meaning "this computer ran out of sockets/ports"
// (WSAENOBUFS, WSAEADDRINUSE, WSAEADDRNOTAVAIL, WSAEMFILE).
const _localExhaustion = {10055, 10048, 10049, 10024};

/// TCP connect scan. Calls [onOpen] for each open port and [onDone] after
/// each port; stops early when [cancelled] returns true.
///
/// [workers] caps how many connections are open at once. Thousands at once
/// exhaust Windows' socket resources and can freeze the whole computer, so
/// keep it in the hundreds; when Windows still runs short, the scan pauses
/// and retries that port instead of counting it as closed.
Future<void> scanPorts(
  InternetAddress addr,
  List<int> ports, {
  required bool Function() cancelled,
  required void Function(int port, int ms) onOpen,
  required void Function() onDone,
  int workers = 500,
  Duration timeout = const Duration(milliseconds: 600),
}) async {
  var next = 0;
  Future<void> worker() async {
    while (next < ports.length && !cancelled()) {
      final port = ports[next++];
      for (var attempt = 0; attempt < 5; attempt++) {
        final sw = Stopwatch()..start();
        try {
          final s = await Socket.connect(addr, port, timeout: timeout);
          s.destroy();
          if (!cancelled()) onOpen(port, sw.elapsedMilliseconds);
        } on SocketException catch (e) {
          if (_localExhaustion.contains(e.osError?.errorCode) && !cancelled()) {
            await Future.delayed(const Duration(milliseconds: 500));
            continue;
          }
        } catch (_) {
          // closed, filtered or timed out
        }
        break;
      }
      if (!cancelled()) onDone();
    }
  }

  await Future.wait(List.generate(workers < ports.length ? workers : ports.length, (_) => worker()));
}
