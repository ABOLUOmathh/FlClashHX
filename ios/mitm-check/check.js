// One file serves both lines of the module: with a response it rewrites it, without one it is the cron task.
if (typeof $response !== 'undefined') {
  let body = $response.body;
  try {
    const data = JSON.parse(body);
    data.flclashhx = 'rewritten';
    body = JSON.stringify(data);
  } catch (e) {
    console.log(`flclashhx-rewrite: not JSON, kept: ${e}`);
  }
  $done({ body });
} else {
  const key = 'flclashhx-check-count';
  const count = Number($persistentStore.read(key) || 0) + 1;
  $persistentStore.write(String(count), key);
  $httpClient.get('https://httpbin.org/get', (error, response) => {
    const result = error ? `失败：${error}` : `HTTP ${response.status}`;
    $notification.post('FlClashHX 验证', `第 ${count} 次`, result);
    $done();
  });
}
