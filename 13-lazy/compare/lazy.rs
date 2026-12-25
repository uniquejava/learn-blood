use std::cell::Cell;

// 这里用 Cell 只为让外层在迭代期间能读到计数，不必先丢弃迭代器。
fn adjusted<'a>(scores: &'a [u64], reads: &'a Cell<usize>) -> impl Iterator<Item = u64> + 'a {
    scores
        .iter()
        .copied()
        .inspect(move |_| reads.set(reads.get() + 1))
        .filter(|&x| x >= 60)
        .map(|x| x + 5)
}

fn main() {
    let scores = [55, 60, 85, 90, 100];
    let eager = Cell::new(0);
    let all: Vec<u64> = adjusted(&scores, &eager).collect();
    let first = all.into_iter().find(|&x| x >= 90).unwrap();
    println!("立即求值：读了 {} 项，首个达标值 {first}", eager.get());

    let reads = Cell::new(0);
    let it = adjusted(&scores, &reads);
    println!("创建迭代器：读了 {} 项", reads.get());
    for value in it {
        println!("next → {value}，已读 {} 项", reads.get());
        if value >= 90 {
            break;
        }
    }

    let data: Vec<u64> = (0..1_000_000).map(|i| i % 100).collect();
    let search = Cell::new(0);
    adjusted(&data, &search).find(|&x| x >= 90).unwrap();
    let sum: u64 = adjusted(&data, &Cell::new(0)).sum();
    println!("百万项：首次达标读了 {} 项，全量求和 {sum}", search.get());
}
