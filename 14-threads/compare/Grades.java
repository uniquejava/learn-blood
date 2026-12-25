import java.util.ArrayList;
import java.util.concurrent.FutureTask;

public class Grades {
    static long sum(long[] scores) {
        long total = 0;
        for (long score : scores) {
            if (score >= 60) total += score + 5;
        }
        return total;
    }

    static long parallel(int n, int workers) throws Exception {
        var tasks = new ArrayList<FutureTask<Long>>();
        var threads = new ArrayList<Thread>();
        int start = 0;
        for (int i = 0; i < workers; i++) {
            int size = n / workers + (i < n % workers ? 1 : 0);
            long[] chunk = new long[size];
            for (int j = 0; j < size; j++) chunk[j] = (start + j) % 100;
            start += size;

            // 每轮创建独立数组。启动后由工作线程独占，靠程序员遵守这个约定。
            var task = new FutureTask<>(() -> sum(chunk));
            var thread = new Thread(task);
            tasks.add(task);
            threads.add(thread);
            thread.start();
        }

        long total = 0;
        for (int i = 0; i < workers; i++) {
            threads.get(i).join();       // 等待线程结束，返回 void
            total += tasks.get(i).get(); // 取出结果，计算失败时抛出异常
        }
        return total;
    }

    public static void main(String[] args) throws Exception {
        for (int workers : new int[]{1, 2, 4, 8}) {
            long total = parallel(1_000_000, workers);
            if (total != 33_800_000) throw new AssertionError(total);
            System.out.println("workers=" + workers + " sum=" + total);
        }
    }
}
