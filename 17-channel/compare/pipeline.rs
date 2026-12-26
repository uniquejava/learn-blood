use std::collections::HashMap;
use std::sync::atomic::{AtomicUsize, Ordering::Relaxed};
use std::sync::mpsc::{sync_channel, TrySendError};
use std::sync::Mutex;
use std::thread;
use std::time::Duration;

struct Page {
    id: usize,
    body: String,
}

fn probe() {
    let (tx, rx) = sync_channel(2);
    let mut overflow = 0;
    for id in 1..=5 {
        match tx.try_send(id) {
            Ok(()) => (),
            Err(TrySendError::Full(_)) => overflow += 1,
            Err(TrySendError::Disconnected(_)) => unreachable!(),
        }
    }
    drop(tx);
    let accepted = rx.iter().count();
    println!("probe accepted={accepted} overflow={overflow}");
}

fn main() {
    probe();
    let (jobs_tx, jobs) = sync_channel(2);
    let jobs = Mutex::new(jobs);
    let (ready_tx, ready) = sync_channel(2);
    let in_flight = AtomicUsize::new(0);
    let peak = AtomicUsize::new(0);
    let mut files = HashMap::new();

    thread::scope(|scope| {
        scope.spawn(move || {
            for id in 1..=12 {
                jobs_tx.send(id).unwrap();
            }
        });
        for _ in 0..2 {
            let tx = ready_tx.clone();
            let (jobs, in_flight, peak) = (&jobs, &in_flight, &peak);
            scope.spawn(move || loop {
                // Release the receiver lock before preparing or sending a page.
                let job = jobs.lock().unwrap().recv();
                let Ok(id) = job else { break };
                let page = Page {
                    id,
                    body: format!("book #{id}"),
                };
                peak.fetch_max(in_flight.fetch_add(1, Relaxed) + 1, Relaxed);
                tx.send(page).unwrap();
            });
        }
        drop(ready_tx);
        for page in ready {
            thread::sleep(Duration::from_millis(10));
            files.insert(format!("book-{}.txt", page.id), page.body);
            in_flight.fetch_sub(1, Relaxed);
        }
    });

    let written = files.len();
    assert_eq!(written, 12);
    assert!(peak.load(Relaxed) <= 5);
    println!("pipeline total=12 workers=2 cap=2 written={written} bounded=true");
}
