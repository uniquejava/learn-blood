use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, Ordering::Relaxed};
use std::sync::mpsc::{channel, RecvTimeoutError};
use std::thread;
use std::time::{Duration, Instant};

struct Mirror(&'static str, u64, bool);

fn wait(delay_ms: u64, cancelled: &AtomicBool) -> bool {
    let deadline = Instant::now() + Duration::from_millis(delay_ms);
    while !cancelled.load(Relaxed) {
        let Some(left) = deadline.checked_duration_since(Instant::now()) else {
            return true;
        };
        thread::park_timeout(left);
    }
    false
}

fn race(primary: Mirror, backup: Mirror, first_success: bool) -> Result<String, String> {
    let cancelled = AtomicBool::new(false);
    let (tx, rx) = channel();
    thread::scope(|scope| {
        let mut workers = Vec::new();
        for (index, Mirror(name, delay, ok)) in [primary, backup].into_iter().enumerate() {
            let tx = tx.clone();
            let flag = &cancelled;
            workers.push(scope.spawn(move || {
                if wait(delay, flag) {
                    let result = if ok {
                        Ok(format!("from-{name}"))
                    } else {
                        Err(format!("{name} unavailable"))
                    };
                    tx.send((index, result)).unwrap();
                }
            }));
        }
        drop(tx);
        let (index, first) = rx.recv().unwrap();
        let winner = if first_success && first.is_err() {
            let (_, second) = rx.recv().unwrap();
            if second.is_err() && index == 0 {
                first
            } else {
                second
            }
        } else {
            first
        };
        cancelled.store(true, Relaxed);
        for worker in workers {
            worker.thread().unpark();
        }
        winner
    })
}

fn download(
    files: &mut HashMap<String, String>,
    path: &str,
    chunks: u64,
    delay_ms: u64,
    timeout_ms: u64,
) -> Result<String, RecvTimeoutError> {
    let part = format!("{path}.part");
    let cancelled = AtomicBool::new(false);
    let (tx, rx) = channel();
    let body = thread::scope(|scope| {
        let writer = scope.spawn(|| {
            let mut body = String::new();
            for i in 1..=chunks {
                if !wait(delay_ms, &cancelled) {
                    files.remove(&part);
                    return;
                }
                body.push_str(&format!("chunk-{i}\n"));
                files.insert(part.clone(), body.clone());
            }
            files.remove(&part);
            tx.send(body).unwrap();
        });
        let result = rx.recv_timeout(Duration::from_millis(timeout_ms));
        if result.is_err() {
            cancelled.store(true, Relaxed);
            writer.thread().unpark();
        }
        result
    })?;
    files.insert(path.to_owned(), body.clone());
    Ok(body)
}

fn main() {
    let winner = race(
        Mirror("primary", 80, true),
        Mirror("backup", 10, true),
        false,
    )
    .unwrap();
    println!("race winner={winner}");
    let winner = race(
        Mirror("primary", 5, false),
        Mirror("backup", 25, true),
        true,
    )
    .unwrap();
    println!("race_ok winner={winner}");

    let mut files = HashMap::new();
    let slow = download(&mut files, "slow.txt", 4, 30, 45);
    assert_eq!(slow, Err(RecvTimeoutError::Timeout));
    println!("timeout status=timed_out clean={}", files.is_empty());
    let body = download(&mut files, "fast.txt", 3, 5, 200).unwrap();
    let clean = files.get("fast.txt") == Some(&body) && !files.contains_key("fast.txt.part");
    println!(
        "complete status=ok lines={} clean={clean}",
        body.lines().count()
    );
}
