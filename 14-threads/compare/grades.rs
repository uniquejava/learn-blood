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

fn parallel(n: usize, workers: usize) -> u64 {
    let mut handles = Vec::new();
    let mut start = 0;
    for i in 0..workers {
        let size = n / workers + usize::from(i < n % workers);
        let chunk: Vec<u64> = (start..start + size).map(|j| (j % 100) as u64).collect();
        start += size;

        // 闭包拥有 chunk，sum 只在子线程内借用它。
        let handle = thread::Builder::new()
            .spawn(move || sum(&chunk))
            .expect("创建线程失败");
        handles.push(handle);
    }

    let mut total = 0;
    for handle in handles {
        total += handle.join().expect("工作线程发生 panic");
    }
    total
}

fn main() {
    for workers in [1, 2, 4, 8] {
        let total = parallel(1_000_000, workers);
        assert_eq!(total, 33_800_000);
        println!("workers={workers} sum={total}");
    }
}
