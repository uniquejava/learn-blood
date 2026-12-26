use std::sync::mpsc::{sync_channel, SyncSender};
use std::sync::{Arc, Mutex};
use std::thread;

struct Account {
    balance: u64,
    log: Vec<u64>,
}

impl Account {
    fn new() -> Self {
        Self {
            balance: 100,
            log: Vec::new(),
        }
    }

    fn withdraw(&mut self, amount: u64) -> bool {
        if self.balance < amount {
            return false;
        }
        self.balance -= amount;
        self.log.push(amount);
        true
    }

    fn report(&self, label: &str, succeeded: usize, total: usize) {
        println!(
            "{label} succeeded={succeeded} rejected={} balance={} entries={}",
            total - succeeded,
            self.balance,
            self.log.len()
        );
    }
}

fn count_results(clients: Vec<thread::JoinHandle<bool>>) -> usize {
    let mut succeeded = 0;
    for client in clients {
        if client.join().unwrap() {
            succeeded += 1;
        }
    }
    succeeded
}

fn run_mutex(label: &str, amounts: &[u64]) {
    let account = Arc::new(Mutex::new(Account::new()));
    let mut clients = Vec::new();
    for &amount in amounts {
        let shared = Arc::clone(&account);
        clients.push(thread::spawn(move || {
            shared.lock().unwrap().withdraw(amount)
        }));
    }
    let succeeded = count_results(clients);
    let account = Arc::into_inner(account).unwrap().into_inner().unwrap();
    account.report(label, succeeded, amounts.len());
}

struct TransferReq {
    amount: u64,
    reply: SyncSender<bool>,
}

fn run_actor(label: &str, amounts: &[u64]) {
    let (tx, requests) = sync_channel::<TransferReq>(1);
    let owner = thread::spawn(move || {
        let mut account = Account::new();
        for req in requests {
            req.reply.send(account.withdraw(req.amount)).unwrap();
        }
        account
    });
    let mut clients = Vec::new();
    for &amount in amounts {
        let tx = tx.clone();
        clients.push(thread::spawn(move || {
            let (reply, rx) = sync_channel(1);
            tx.send(TransferReq { amount, reply }).unwrap();
            rx.recv().unwrap()
        }));
    }
    let succeeded = count_results(clients);
    drop(tx);
    let account = owner.join().unwrap();
    account.report(label, succeeded, amounts.len());
}

fn main() {
    let two = [80, 80];
    let ten = [20; 10];
    run_mutex("mutex_two", &two);
    run_actor("actor_two", &two);
    run_mutex("mutex_ten", &ten);
    run_actor("actor_ten", &ten);
}
