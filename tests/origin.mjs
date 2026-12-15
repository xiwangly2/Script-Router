// node --experimental-strip-types --test tests/origin.mjs (Node 22.6+)
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';
import { handleRequest } from '../src/router.ts';

const assets = new Map();
async function getContent(path) {
  if (!assets.has(path)) assets.set(path, await readFile(new URL('../' + path, import.meta.url), 'utf8'));
  return assets.get(path);
}

function route(origin, path, agent, override, method = 'GET') {
  const headers = {
    'user-agent': agent,
    'x-forwarded-host': 'ignored.example',
    'x-forwarded-proto': 'http',
  };
  return handleRequest(new Request(origin + path, { method, headers }), getContent, override);
}

test('each HTML and menu response uses its own domain and port', async () => {
  for (const origin of ['https://one.example', 'https://two.example:8443', 'http://[::1]:8080', 'https://one.example']) {
    for (const [path, agent] of [['/', 'Mozilla/5.0'], ['/', 'curl'], ['/index.sh', 'wget'], ['/main.bash', 'curl'], ['/?file=main.bash', 'curl']]) {
      const response = await route(origin, path, agent);
      assert.equal(response.status, 200);
      assert.equal(response.headers.get('Cache-Control'), 'no-store');
      const body = await response.text();
      assert.ok(body.includes(origin));
      assert.doesNotMatch(body, /__SCRIPT_ROUTER_ORIGIN__|ignored\.example/);
    }
  }
});

test('fixed origin is normalized and validated before rendering', async () => {
  for (const agent of ['curl', 'Mozilla/5.0']) {
    const response = await route('http://internal:8080', '/', agent, 'https://public.example:443/');
    assert.match(await response.text(), /https:\/\/public\.example['"]/);
    for (const invalid of ['ftp://a', 'https://a/path', 'https://a@b', 'https://a#abc', 'https://a:99999', "https://a'b"]) {
      assert.equal((await route('https://example.org', '/', agent, invalid)).status, 500);
    }
  }
});

test('ordinary scripts are unchanged, HEAD has no body', async () => {
  const origin = 'https://one.example';
  for (const [path, agent, file] of [['/arch.sh', 'curl', 'arch.sh'], ['/kdump.sh', 'wget', 'kdump.sh'], ['/', 'PowerShell', 'index.ps1']]) {
    assert.equal(await (await route(origin, path, agent)).text(), await getContent('scripts/' + file));
  }
  assert.equal(await (await route(origin, '/main.bash', 'curl', undefined, 'HEAD')).text(), '');
});
