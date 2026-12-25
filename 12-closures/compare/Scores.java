import java.util.List;
import java.util.function.IntSupplier;
import java.util.function.IntUnaryOperator;

public class Scores {
    static int twice(int score, IntUnaryOperator rule) {
        return rule.applyAsInt(rule.applyAsInt(score));
    }

    static int firstOr(List<Integer> scores, IntSupplier fallback) {
        return scores.isEmpty() ? fallback.getAsInt() : scores.get(0);
    }

    static void report(List<Integer> scores, int pass) {
        var passed = scores.stream().filter(score -> score >= pass).toList();
        var labels = passed.stream().map(score -> score + " 分").toList();
        boolean excellent = scores.stream().anyMatch(score -> score >= 90);
        long failed = scores.stream().filter(score -> score < pass).count();
        int bonus = 2;
        int adjusted = twice(85, score -> score + bonus);
        int first = firstOr(passed, () -> 0);

        System.out.println("及格：" + String.join("、", labels));
        System.out.println("有人达到 90 分：" + excellent);
        System.out.println("未及格人数：" + failed);
        System.out.println("两次加分后：" + adjusted);
        System.out.println("首个及格分（缺省 0）：" + first);
    }

    // 顺序流演示。打印只为观察，不要让业务逻辑依赖流操作的副作用。
    static void trace(List<Integer> scores) {
        var recorded = scores.stream().map(score -> {
            System.out.print("M" + score + " ");
            return score;
        });
        System.out.print("| ");
        boolean found = recorded.anyMatch(score -> {
            System.out.print("A" + score + " ");
            return score >= 60;
        });
        System.out.println("=> " + found);
    }

    public static void main(String[] args) {
        var scores = List.of(55, 60, 85, 90, 100);
        if (args.length > 0 && args[0].equals("trace")) {
            trace(scores);
        } else {
            report(scores, 60);
        }
    }
}
