use std::collections::HashMap;

#[derive(Clone, Copy)]
struct Grade {
    points: u64,
}

struct Student {
    name: String,
    grade: Grade,
}

fn name_of(student: &Student) -> &str {
    &student.name
}

fn rename(student: &mut Student, new_name: &str) {
    student.name = new_name.to_owned();
}

fn index_scores(students: &[Student]) -> HashMap<String, Grade> {
    let mut scores = HashMap::new();
    for student in students {
        scores.insert(student.name.clone(), student.grade);
    }
    scores
}

fn into_scores(students: Vec<Student>) -> HashMap<String, Grade> {
    let mut scores = HashMap::new();
    for student in students {
        scores.insert(student.name, student.grade);
    }
    scores
}

fn main() {
    let mut students = vec![Student {
        name: String::from("小夏"),
        grade: Grade { points: 90 },
    }];
    let old = index_scores(&students);
    let name = name_of(&students[0]);
    println!("改名前：{name}");
    rename(&mut students[0], "小林");
    let current = into_scores(students);

    let before = old.get("小夏").unwrap();
    let after = current.get("小林").cloned().unwrap();
    assert!(!old.contains_key("小林") && !current.contains_key("小夏"));
    println!("旧索引：小夏 {}", before.points);
    println!("新索引：小林 {}", after.points);
}
