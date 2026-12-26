import java.util.ArrayList;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.BlockingQueue;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;

public class Ledger {
    static class Account {
        int balance = 100;
        final ArrayList<Integer> log = new ArrayList<>();

        boolean withdraw(int amount) {
            if (balance < amount) return false;
            balance -= amount;
            log.add(amount);
            return true;
        }

        void report(String label, int succeeded, int total) {
            System.out.printf("%s succeeded=%d rejected=%d balance=%d entries=%d%n",
                    label, succeeded, total - succeeded, balance, log.size());
        }
    }

    record TransferReq(int amount, BlockingQueue<Boolean> reply) {}

    static int countResults(ArrayList<Future<Boolean>> clients) throws Exception {
        int succeeded = 0;
        for (var client : clients) {
            if (client.get()) succeeded++;
        }
        return succeeded;
    }

    static void runMutex(ExecutorService pool, String label, int[] amounts) throws Exception {
        var account = new Account();
        var clients = new ArrayList<Future<Boolean>>();
        for (int amount : amounts) {
            clients.add(pool.submit(() -> {
                synchronized (account) {
                    return account.withdraw(amount);
                }
            }));
        }
        account.report(label, countResults(clients), amounts.length);
    }

    static void runActor(ExecutorService pool, String label, int[] amounts) throws Exception {
        var requests = new ArrayBlockingQueue<TransferReq>(1);
        // BlockingQueue has no close operation.
        var stop = new TransferReq(0, null);
        var owner = pool.submit(() -> {
            var account = new Account();
            while (true) {
                var req = requests.take();
                if (req == stop) return account;
                req.reply().put(account.withdraw(req.amount()));
            }
        });
        var clients = new ArrayList<Future<Boolean>>();
        for (int amount : amounts) {
            clients.add(pool.submit(() -> {
                var reply = new ArrayBlockingQueue<Boolean>(1);
                requests.put(new TransferReq(amount, reply));
                return reply.take();
            }));
        }
        int succeeded = countResults(clients);
        requests.put(stop);
        owner.get().report(label, succeeded, amounts.length);
    }

    public static void main(String[] args) throws Exception {
        int[] two = {80, 80};
        int[] ten = {20, 20, 20, 20, 20, 20, 20, 20, 20, 20};
        var pool = Executors.newFixedThreadPool(ten.length + 1);
        try {
            runMutex(pool, "mutex_two", two);
            runActor(pool, "actor_two", two);
            runMutex(pool, "mutex_ten", ten);
            runActor(pool, "actor_ten", ten);
        } finally {
            pool.shutdownNow();
        }
    }
}
