import { test } from 'node:test';
import assert from 'node:assert/strict';
import { checkUrl, isBlockedHostname, isPrivateIp, toUrl } from '../src/guard';

test('private, loopback, link-local and metadata addresses are refused', () => {
  for (const ip of ['127.0.0.1', '10.1.2.3', '172.16.0.1', '172.31.255.255', '192.168.1.1', '169.254.169.254', '100.64.0.1', '0.0.0.0', '224.0.0.1', '::1', '::', 'fe80::1', 'fd12:3456::1', '::ffff:127.0.0.1', '::ffff:a9fe:a9fe']) {
    assert.equal(isPrivateIp(ip), true, ip);
  }
  for (const ip of ['8.8.8.8', '1.1.1.1', '172.32.0.1', '172.15.0.1', '2606:4700:4700::1111']) {
    assert.equal(isPrivateIp(ip), false, ip);
  }
});

test('internal-looking hostnames are refused', () => {
  for (const h of ['localhost', 'foo.localhost', 'printer.local', 'db.internal', 'metadata', 'router.lan']) assert.equal(isBlockedHostname(h), true, h);
  assert.equal(isBlockedHostname('example.com'), false);
});

test('checkUrl rejects bad schemes, credentials and obfuscated loopback forms', async () => {
  for (const u of ['file:///etc/passwd', 'javascript:alert(1)', 'ftp://example.com', 'https://user:pw@example.com', 'http://127.0.0.1:8080', 'http://2130706433/', 'http://0x7f.1/', 'http://[::1]/', 'http://169.254.169.254/latest/meta-data/', 'http://localhost:3000']) {
    assert.equal((await checkUrl(u)).ok, false, u);
  }
  assert.equal((await checkUrl('https://1.1.1.1/')).ok, true);
  assert.equal((await checkUrl('http://127.0.0.1/', { allowPrivate: true })).ok, true);
});

test('omnibox: urls open, bare domains get https, everything else searches', () => {
  assert.equal(toUrl('https://example.com/a'), 'https://example.com/a');
  assert.equal(toUrl('example.com'), 'https://example.com');
  assert.equal(toUrl('example.com/path?q=1'), 'https://example.com/path?q=1');
  assert.equal(toUrl('lofi hip hop'), 'https://duckduckgo.com/?q=lofi%20hip%20hop');
  assert.equal(toUrl('what is 3.5 plus 2'), 'https://duckduckgo.com/?q=what%20is%203.5%20plus%202');
  assert.equal(toUrl('   '), null);
  // Dangerous schemes are passed through untouched so checkUrl can reject them.
  assert.equal(toUrl('javascript:alert(1)'), 'javascript:alert(1)');
  assert.equal(toUrl('file:///etc/passwd'), 'file:///etc/passwd');
});
