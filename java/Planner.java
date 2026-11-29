import java.time.LocalDate;
import java.util.*;

// Input consists of tab-separated DATE, ITEM and LOT records from the database.
public class Planner {
    record Line(long product, long boxes) {}
    record Lot(long id, long product, LocalDate expiry, long boxes) {}
    record Pick(long product, long lot, long boxes) {}

    interface AllocationPolicy {
        List<Pick> allocate(List<Line> lines, List<Lot> lots, LocalDate day);
    }

    static abstract class OrderedPolicy implements AllocationPolicy {
        protected abstract Comparator<Lot> priority();

        public List<Pick> allocate(List<Line> lines, List<Lot> lots, LocalDate day) {
            Map<Long, List<Lot>> available = new HashMap<>();
            for (Lot lot : lots) {
                if (!lot.expiry().isBefore(day) && lot.boxes() > 0) {
                    available.computeIfAbsent(lot.product(), key -> new ArrayList<>()).add(lot);
                }
            }
            List<Pick> picks = new ArrayList<>();
            for (Line line : lines) {
                List<Lot> group = available.getOrDefault(line.product(), new ArrayList<>());
                group.sort(priority());
                long remaining = line.boxes();
                for (Lot lot : group) {
                    long count = Math.min(remaining, lot.boxes());
                    picks.add(new Pick(line.product(), lot.id(), count));
                    remaining -= count;
                    if (remaining == 0) break;
                }
                if (remaining > 0) {
                    throw new IllegalArgumentException("SHORT " + line.product() + " " + remaining);
                }
            }
            return picks;
        }
    }

    static final class FefoPolicy extends OrderedPolicy {
        protected Comparator<Lot> priority() {
            return Comparator.comparing(Lot::expiry).thenComparingLong(Lot::id);
        }
    }

    public static void main(String[] args) {
        Scanner input = new Scanner(System.in);
        LocalDate day = LocalDate.parse(input.nextLine());
        List<Line> lines = new ArrayList<>();
        List<Lot> lots = new ArrayList<>();
        while (input.hasNextLine()) {
            String[] row = input.nextLine().split("\t");
            if (row[0].equals("ITEM")) {
                lines.add(new Line(Long.parseLong(row[1]), Long.parseLong(row[2])));
            } else if (row[0].equals("LOT")) {
                lots.add(new Lot(Long.parseLong(row[1]), Long.parseLong(row[2]),
                    LocalDate.parse(row[3]), Long.parseLong(row[4])));
            } else {
                throw new IllegalArgumentException("Unknown record");
            }
        }
        AllocationPolicy policy = new FefoPolicy();
        try {
            for (Pick pick : policy.allocate(lines, lots, day)) {
                System.out.println(pick.product() + " " + pick.lot() + " " + pick.boxes());
            }
        } catch (IllegalArgumentException error) {
            System.err.println(error.getMessage());
            System.exit(2);
        }
    }
}
