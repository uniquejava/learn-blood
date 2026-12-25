// 调用生成器函数只创建一个迭代器。执行到 yield 时暂停，下一次 next() 继续。
function* adjusted(scores, stats) {
  for (const score of scores) {
    stats.reads++;
    if (score >= 60) yield score + 5;
  }
}

const scores = [55, 60, 85, 90, 100];
let reads = 0;
const eager = scores
  .filter(x => { reads++; return x >= 60; })
  .map(x => x + 5)
  .find(x => x >= 90);
console.log(`立即求值：读了 ${reads} 项，首个达标值 ${eager}`);

const stats = { reads: 0 };
const it = adjusted(scores, stats);
console.log(`创建迭代器：读了 ${stats.reads} 项`);
for (const value of it) {
  console.log(`next → ${value}，已读 ${stats.reads} 项`);
  if (value >= 90) break;
}

const data = Array.from({ length: 1_000_000 }, (_, i) => i % 100);
const search = { reads: 0 };
for (const x of adjusted(data, search)) {
  if (x >= 90) break;
}
// 再从头遍历，创建新的生成器。
let sum = 0;
for (const x of adjusted(data, { reads: 0 })) sum += x;
console.log(`百万项：首次达标读了 ${search.reads} 项，全量求和 ${sum}`);
