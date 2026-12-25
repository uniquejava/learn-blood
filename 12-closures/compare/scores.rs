fn twice(score: u64, mut rule: impl FnMut(u64) -> u64) -> u64 {
    let first = rule(score);
    rule(first)
}

fn first_or(scores: &[u64], fallback: impl FnOnce() -> u64) -> u64 {
    scores.first().copied().unwrap_or_else(fallback)
}

fn report(scores: &[u64], pass: u64) {
    let passed: Vec<u64> = scores
        .iter()
        .copied()
        .filter(|&score| score >= pass)
        .collect();
    let labels: Vec<String> = passed.iter().map(|score| format!("{score} 分")).collect();
    let excellent = scores.iter().any(|&score| score >= 90);
    let failed = scores.iter().copied().filter(|&score| score < pass).count();
    let bonus = 2;
    let adjusted = twice(85, |score| score + bonus);
    let first = first_or(&passed, || 0);

    println!("及格：{}", labels.join("、"));
    println!("有人达到 90 分：{excellent}");
    println!("未及格人数：{failed}");
    println!("两次加分后：{adjusted}");
    println!("首个及格分（缺省 0）：{first}");
}

fn trace(scores: &[u64]) {
    let mut recorded = scores.iter().copied().map(|score| {
        print!("M{score} ");
        score
    });
    print!("| ");
    let found = recorded.any(|score| {
        print!("A{score} ");
        score >= 60
    });
    println!("=> {found}");
}

fn main() {
    let scores = [55, 60, 85, 90, 100];
    if std::env::args().nth(1).as_deref() == Some("trace") {
        trace(&scores);
    } else {
        report(&scores, 60);
    }
}
