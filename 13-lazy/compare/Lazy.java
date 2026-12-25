import java.util.Arrays;
import java.util.stream.IntStream;

public class Lazy {
    static class Stats {
        int reads;
        boolean passes(int score) {
            reads++;
            return score >= 60;
        }
    }

    // 顺序流里记录调用次数，仅用于观察执行顺序。
    static IntStream adjusted(int[] scores, Stats stats) {
        return Arrays.stream(scores).filter(stats::passes).map(x -> x + 5);
    }

    public static void main(String[] args) {
        int[] scores = {55, 60, 85, 90, 100};
        var eager = new Stats();
        int[] all = adjusted(scores, eager).toArray();
        int first = Arrays.stream(all).filter(x -> x >= 90).findFirst().orElseThrow();
        System.out.println("立即求值：读了 " + eager.reads + " 项，首个达标值 " + first);

        var stats = new Stats();
        var it = adjusted(scores, stats).iterator();
        System.out.println("创建迭代器：读了 " + stats.reads + " 项");
        while (it.hasNext()) {
            int value = it.nextInt();
            System.out.println("next → " + value + "，已读 " + stats.reads + " 项");
            if (value >= 90) break;
        }

        int[] data = IntStream.range(0, 1_000_000).map(i -> i % 100).toArray();
        var search = new Stats();
        adjusted(data, search).filter(x -> x >= 90).findFirst().orElseThrow();
        long sum = adjusted(data, new Stats()).asLongStream().sum();
        System.out.println("百万项：首次达标读了 " + search.reads + " 项，全量求和 " + sum);
    }
}
