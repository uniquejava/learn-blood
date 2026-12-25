import java.util.HashMap;
import java.util.List;
import java.util.Map;

public class Grades {
    record Grade(long points) {}

    static class Student {
        String name;
        final Grade grade;

        Student(String name, Grade grade) {
            this.name = name;
            this.grade = grade;
        }
    }

    static Map<String, Grade> indexScores(List<Student> students) {
        var scores = new HashMap<String, Grade>();
        for (Student s : students) {
            // 复制两个引用值。String 不可变，本例中的 Grade 也不可变。
            scores.put(s.name, s.grade);
        }
        return scores;
    }

    static void rename(Student s, String newName) {
        s.name = newName;
    }

    public static void main(String[] args) {
        var students = List.of(new Student("小夏", new Grade(90)));
        var old = indexScores(students);
        var alias = students.get(0);
        System.out.println("改名前：" + alias.name);
        rename(alias, "小林");
        var current = indexScores(students);
        // 传参后仍然可以访问原列表，alias 和列表指向同一个学生。
        assert alias == students.get(0);
        assert !old.containsKey("小林") && !current.containsKey("小夏");
        System.out.println("旧索引：小夏 " + old.get("小夏").points());
        System.out.println("新索引：小林 " + current.get("小林").points());
    }
}
