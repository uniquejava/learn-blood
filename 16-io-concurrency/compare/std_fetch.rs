use std::io::{BufRead, BufReader, Read, Write};
use std::net::{SocketAddr, TcpListener, TcpStream};
use std::sync::mpsc;
use std::thread;
use std::time::Duration;

const COUNT: usize = 16;
const TIMEOUT: Duration = Duration::from_secs(5);

fn json(id: usize) -> String {
    format!(r#"{{"id":{id},"title":"Book #{id}"}}"#)
}

fn serve(mut socket: TcpStream) {
    socket.set_read_timeout(Some(TIMEOUT)).unwrap();
    socket.set_write_timeout(Some(TIMEOUT)).unwrap();
    let mut lines = BufReader::new(&socket).lines();
    let first = lines.next().unwrap().unwrap();
    for line in lines {
        if line.unwrap().is_empty() {
            break;
        }
    }
    let id = first
        .strip_prefix("GET /books/")
        .and_then(|s| s.strip_suffix(" HTTP/1.1"))
        .and_then(|s| s.parse().ok());
    let (status, body) = match id {
        Some(id) => {
            thread::sleep(Duration::from_millis(25));
            ("200 OK", json(id))
        }
        None => ("404 Not Found", String::new()),
    };
    write!(socket, "HTTP/1.1 {status}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}", body.len()).unwrap();
}

fn fetch(addr: SocketAddr, id: usize) -> String {
    let mut socket = TcpStream::connect_timeout(&addr, TIMEOUT).unwrap();
    socket.set_read_timeout(Some(TIMEOUT)).unwrap();
    socket.set_write_timeout(Some(TIMEOUT)).unwrap();
    write!(
        socket,
        "GET /books/{id} HTTP/1.1\r\nHost: {addr}\r\nConnection: close\r\n\r\n"
    )
    .unwrap();
    let mut response = String::new();
    socket.read_to_string(&mut response).unwrap();
    let (head, body) = response.split_once("\r\n\r\n").unwrap();
    assert!(head.starts_with("HTTP/1.1 200 OK\r\n"));
    body.to_owned()
}

fn report(mode: &str, books: Vec<String>) {
    assert_eq!(books.len(), COUNT);
    for (i, book) in books.iter().enumerate() {
        assert_eq!(book, &json(i + 1));
    }
    let title = |i: usize| {
        let (_, value) = books[i].split_once(r#""title":""#).unwrap();
        value.strip_suffix(r#""}"#).unwrap()
    };
    println!(
        "{mode} count={} first={} last={}",
        books.len(),
        title(0),
        title(COUNT - 1)
    );
}

fn main() {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let addr = listener.local_addr().unwrap();
    let server = thread::spawn(move || {
        thread::scope(|scope| {
            for _ in 0..3 * COUNT {
                let (socket, _) = listener.accept().unwrap();
                scope.spawn(move || serve(socket));
            }
        });
    });

    thread::scope(|scope| {
        report("serial", (1..=COUNT).map(|id| fetch(addr, id)).collect());

        // The batch uses a completion queue and blocking std threads.
        let (tx, rx) = mpsc::channel();
        for i in 0..COUNT {
            let tx = tx.clone();
            scope.spawn(move || tx.send((i, fetch(addr, i + 1))).unwrap());
        }
        drop(tx);
        let mut batch = vec![String::new(); COUNT];
        for (i, book) in rx {
            batch[i] = book;
        }
        report("reactor", batch);

        let jobs: Vec<_> = (1..=COUNT)
            .map(|id| scope.spawn(move || fetch(addr, id)))
            .collect();
        report(
            "tasks",
            jobs.into_iter().map(|job| job.join().unwrap()).collect(),
        );
    });
    server.join().unwrap();
}
