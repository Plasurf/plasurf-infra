// 컨테이너의 모든 주소로 들어온 연결을 127.0.0.1의 다른 포트로 잇는다. 사용: node port-forward.js <받을 포트> <보낼 포트>
const net = require("node:net");

const [listenPort, targetPort] = process.argv.slice(2).map(Number);

net.createServer((client) => {
  const target = net.connect(targetPort, "127.0.0.1");
  client.on("error", () => target.destroy());
  target.on("error", () => client.destroy());
  client.pipe(target).pipe(client);
}).listen(listenPort, "0.0.0.0");
