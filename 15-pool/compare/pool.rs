use std::sync::atomic::{AtomicUsize, Ordering};
use std::thread;

fn sum(scores: &[u64]) -> u64 {
    let mut total = 0;
    for &score in scores {
        if score >= 60 {
            total += score + 5;
        }
    }
    total
}

fn scoped(chunks: &[&[u64]], workers: usize) -> u64 {
    let next = AtomicUsize::new(0);
    thread::scope(|scope| {
        let mut handles = Vec::new();
        for _ in 0..workers {
            handles.push(scope.spawn(|| {
                let mut total = 0;
                while let Some(chunk) = chunks.get(next.fetch_add(1, Ordering::Relaxed)) {
                    total += sum(chunk);
                }
                total
            }));
        }
        handles.into_iter().map(|h| h.join().unwrap()).sum()
    })
}

fn par_map(chunks: &[&[u64]], workers: usize) -> u64 {
    let mut partials = vec![0; chunks.len()];
    let size = chunks.len().div_ceil(workers);
    thread::scope(|scope| {
        for (input, output) in chunks.chunks(size).zip(partials.chunks_mut(size)) {
            scope.spawn(move || {
                for (chunk, slot) in input.iter().zip(output) {
                    *slot = sum(chunk);
                }
            });
        }
    });
    partials.into_iter().sum()
}

fn report(mode: &str, total: u64) {
    assert_eq!(total, 33_800_000);
    println!("{mode} chunks=64 sum={total}");
}

fn main() {
    let scores: Vec<u64> = (0..1_000_000).map(|i| i % 100).collect();
    let chunks: Vec<_> = scores.chunks(scores.len() / 64).collect();
    let width = thread::available_parallelism().map_or(1, |n| n.get());
    let workers = width.min(chunks.len());
    report("scope", scoped(&chunks, workers));
    report("par_map", par_map(&chunks, workers));
    report("bounded max=4", scoped(&chunks, workers.min(4)));
}
