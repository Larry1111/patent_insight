import { Overview } from "../components/Overview";
import { getOverview } from "../lib/overview";

export const dynamic = "force-dynamic";

export default async function Page() {
  return <Overview data={await getOverview("batteries")} />;
}
