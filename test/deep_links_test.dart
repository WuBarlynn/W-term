import 'package:flutter_test/flutter_test.dart';
import 'package:wterm/app/deep_links.dart';

void main() {
  test('deep links build a quick-connect profile without credentials', () {
    final profile = hostProfileFromDeepLink(
      Uri.parse(
        'wterm://connect?host=example.com&port=2222&username=deploy&name=Prod',
      ),
    );
    expect(profile?.host, 'example.com');
    expect(profile?.port, 2222);
    expect(profile?.username, 'deploy');
    expect(profile?.name, 'Prod');
  });

  test('invalid deep links are rejected', () {
    expect(hostProfileFromDeepLink(Uri.parse('https://example.com')), isNull);
    expect(hostProfileFromDeepLink(Uri.parse('wterm://other?host=a')), isNull);
    expect(hostProfileFromDeepLink(Uri.parse('wterm://connect')), isNull);
    expect(
      hostProfileFromDeepLink(Uri.parse('wterm://connect?host=a&port=0')),
      isNull,
    );
    expect(
      hostProfileFromDeepLink(
        Uri.parse('wterm://connect?host=a%20b&username=root'),
      ),
      isNull,
    );
  });

  test('Linux launch arguments accept only valid connect URLs', () {
    final uri = deepLinkFromArguments([
      '/opt/wterm/wterm',
      '--flag',
      'wterm://connect?host=example.com&port=2200&username=deploy',
    ]);
    expect(uri?.host, 'connect');
    expect(uri?.queryParameters['host'], 'example.com');
    expect(deepLinkFromArguments(['wterm://other?host=example.com']), isNull);
    expect(deepLinkFromArguments(['/opt/wterm/wterm']), isNull);
  });

  test('credentials in a deep link are ignored', () {
    final profile = hostProfileFromDeepLink(
      Uri.parse(
        'wterm://connect?host=example.com&username=root&password=secret',
      ),
    );
    expect(profile, isNotNull);
    expect(profile!.identityId, isEmpty);
  });

  test('external ssh URLs parse one-time credentials and safe fields', () {
    final request = parseExternalSshUri(
      Uri.parse(
        'ssh://deploy:p%40ss@bastion.example:2222?name=%E8%BF%90%E7%BB%B4&token=otp-9',
      ),
    );
    expect(request, isNotNull);
    expect(request!.host, 'bastion.example');
    expect(request.port, 2222);
    expect(request.username, 'deploy');
    expect(request.password, 'p@ss');
    expect(request.token, 'otp-9');
    expect(request.secret, 'p@ss');
    expect(request.name, '运维');
    expect(request.source, 'ssh');
    expect(parseExternalSshLink('ssh://host:0'), isNull);
    expect(parseExternalSshUri(Uri.parse('https://host')), isNull);
    expect(parseExternalSshUri(Uri.parse('ssh://bad%20host')), isNull);
  });

  test('xshell and iterm2 wrappers extract safe ssh connection targets', () {
    final nested = parseExternalSshUri(
      Uri.parse('xshell://ssh://root:secret@10.0.0.8:22?name=Jump'),
    );
    expect(nested?.host, '10.0.0.8');
    expect(nested?.username, 'root');
    expect(nested?.secret, 'secret');
    expect(nested?.source, 'xshell');

    final openUrl = parseExternalSshUri(
      Uri.parse('xshell://open?url=ssh%3A%2F%2Fops%40bastion.test%3A2200'),
    );
    expect(openUrl?.host, 'bastion.test');
    expect(openUrl?.port, 2200);
    expect(openUrl?.username, 'ops');

    final command = parseExternalSshUri(
      Uri.parse(
        'iterm2:/command?c=ssh%20ops%40bastion.test%20-p%202202%20-l%20admin',
      ),
    );
    expect(command?.host, 'bastion.test');
    expect(command?.port, 2202);
    expect(command?.username, 'admin');
    expect(command?.source, 'iterm2');

    expect(
      parseExternalSshUri(Uri.parse('iterm2://ssh://user@bastion.test:22'))
          ?.host,
      'bastion.test',
    );
    expect(
      parseExternalSshUri(
        Uri.parse('iterm2:/command?c=ssh%20-o%20ProxyCommand%3Dcalc%20host'),
      ),
      isNull,
    );
    expect(
      parseExternalSshUri(Uri.parse('iterm2:/command?c=rm%20-rf%20%2F')),
      isNull,
    );
    expect(
      parseExternalSshUri(
        Uri.parse('iterm2:/command?c=ssh%20ops%40bastion.test%3A0'),
      ),
      isNull,
    );
    final ipv6 = parseExternalSshUri(
      Uri.parse(
        'iterm2:/command?c=ssh%20ops%40%5B2001%3Adb8%3A%3A1%5D%20-p%2022',
      ),
    );
    expect(ipv6?.host, '2001:db8::1');
    expect(ipv6?.port, 22);
    expect(
      parseExternalSshUri(Uri.parse('xshell://open?host=%5Bbad&port=22')),
      isNull,
    );
  });

  test('desktop arguments accept external terminal schemes', () {
    final uri = deepLinkFromArguments([
      '/opt/wterm/wterm',
      'ssh://deploy@bastion.example:2222?name=Prod',
    ]);
    expect(uri?.scheme, 'ssh');
    expect(
      deepLinkFromArguments(['xshell://ssh://root@bastion.example:22'])?.scheme,
      'xshell',
    );
    expect(
      deepLinkFromArguments(['iterm2:/command?c=ssh%20ops%40bastion.example'])
          ?.scheme,
      'iterm2',
    );
    expect(deepLinkFromArguments(['not-a-link']), isNull);
  });
}
