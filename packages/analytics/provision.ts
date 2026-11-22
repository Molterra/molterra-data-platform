import { pathToFileURL } from "node:url";

const cloud = "https://us.posthog.com";
const organization = "01a17111-42d1-0000-37dc-5e82315365e8";
const protectedProject = 686471;
const projectName = "Molterra Consumer Development";
const dashboardTag = "molterra-consumer-offers-v1";
const dashboardName = "Contribution offers";
const activity = (event: string) => ({ kind: "EventsNode", event });
const dateRange = { date_from: "-30d" };

const insights = [
  {
    key: "conversion",
    name: "Offer to reward credit",
    description: "Share of tracked offers that earned an internal reward credit within seven days of creation.",
    source: {
      kind: "FunnelsQuery",
      series: ["offer_created", "reward_credited"].map(activity),
      funnelsFilter: { funnelOrderType: "ordered", funnelWindowInterval: 7, funnelWindowIntervalUnit: "day" },
      dateRange,
    },
  },
  {
    key: "decisions",
    name: "Daily offer decisions",
    description: "Counts of recorded acceptances and declines on the day of the decision. An unanswered offer contributes to neither series.",
    source: {
      kind: "TrendsQuery", interval: "day",
      series: ["offer_accepted", "offer_declined"].map(event => ({ ...activity(event), math: "total" })),
      trendsFilter: { display: "ActionsBar" }, dateRange,
    },
  },
  {
    key: "credits",
    name: "Daily reward credits",
    description: "Count of recorded internal reward grants by credit date. A grant can precede cash-out.",
    source: {
      kind: "TrendsQuery", interval: "day",
      series: [{ ...activity("reward_credited"), math: "total" }],
      trendsFilter: { display: "ActionsLineGraph" }, dateRange,
    },
  },
];

type Entity = { id: number; name?: string; tags?: string[] };
type Dashboard = Entity & { tiles?: { insight?: Entity | null }[] };
type Project = { id: number; name: string; organization: string; is_demo: boolean };
type Page<T> = { results: T[]; next: string | null };
type Settings = { projectId: string; apiKey: string };

export async function provision(settings: Settings, send: typeof fetch = fetch): Promise<string> {
  const { projectId, apiKey } = settings;
  if (!/^[1-9]\d*$/.test(projectId) || !Number.isSafeInteger(Number(projectId)) || Number(projectId) === protectedProject) {
    throw new Error("Supply the numeric project ID of the dedicated consumer development project.");
  }
  if (!apiKey) throw new Error("Set POSTHOG_ADMIN_API_KEY for the provisioning process.");
  const base = new URL(`/api/projects/${projectId}/`, cloud);

  async function request<T>(path: string, body?: object): Promise<T> {
    const url = new URL(path, base);
    if (url.origin !== base.origin || !url.pathname.startsWith(base.pathname)) {
      throw new Error("PostHog URL outside the selected project.");
    }
    const response = await send(url, {
      method: body === undefined ? "GET" : "POST",
      redirect: "error",
      headers: { Authorization: `Bearer ${apiKey}`, "Content-Type": "application/json" },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    if (!response.ok) throw new Error(`PostHog returned HTTP ${response.status} for ${url.pathname}`);
    return await response.json() as T;
  }

  const target = await request<Project>("");
  if (target.id !== Number(projectId) || target.name !== projectName || target.organization !== organization || target.is_demo !== false) {
    throw new Error(`Expected the dedicated ${projectName} project in the Molterra organization.`);
  }

  const candidates: Entity[] = [];
  let page: string | null = "dashboards/?limit=100";
  while (page) {
    const result: Page<Entity> = await request<Page<Entity>>(page);
    candidates.push(...result.results.filter(d => d.name === dashboardName || d.tags?.includes(dashboardTag)));
    page = result.next;
  }
  if (candidates.length > 1 || (candidates.length === 1 && !candidates[0]?.tags?.includes(dashboardTag))) {
    throw new Error("A dashboard name or management tag conflicts. Check the project before provisioning.");
  }

  const dashboard = candidates[0] ?? await request<Dashboard>("dashboards/", {
    name: dashboardName, tags: [dashboardTag],
    description: "Each funnel entrant is one offer. These charts cover offers with analytics enabled. The database records all contribution decisions and reward credits.",
  });
  const detailPath = `dashboards/${dashboard.id}/`;
  async function readTiles(): Promise<Entity[]> {
    const detail = await request<Dashboard>(detailPath);
    if (!detail.tags?.includes(dashboardTag) || !Array.isArray(detail.tiles)) {
      throw new Error("PostHog did not return the managed dashboard and its tiles.");
    }
    return detail.tiles.flatMap(tile => tile.insight ? [tile.insight] : []);
  }

  const tiles = await readTiles();
  for (const insight of insights) {
    const tag = `${dashboardTag}-${insight.key}`;
    const matches = tiles.filter(tile => tile.tags?.includes(tag) || tile.name === insight.name);
    if (matches.length > 1 || (matches.length === 1 && !matches[0]?.tags?.includes(tag))) {
      throw new Error(`A dashboard tile conflicts with "${insight.name}".`);
    }
    if (matches.length === 0) {
      await request("insights/", {
        name: insight.name, description: insight.description, saved: true, tags: [tag],
        dashboards: [dashboard.id], query: { kind: "InsightVizNode", source: insight.source },
      });
    }
  }
  const saved = await readTiles();
  for (const insight of insights) {
    if (saved.filter(tile => tile.tags?.includes(`${dashboardTag}-${insight.key}`)).length !== 1) {
      throw new Error(`Expected one saved tile for "${insight.name}".`);
    }
  }
  return new URL(`/project/${projectId}/dashboard/${dashboard.id}`, cloud).href;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    const url = await provision({
      projectId: process.env.POSTHOG_CONSUMER_PROJECT_ID ?? "",
      apiKey: process.env.POSTHOG_ADMIN_API_KEY ?? "",
    });
    console.log(url);
  } catch (error) {
    console.error(error instanceof Error ? error.message : "PostHog provisioning failed.");
    process.exitCode = 1;
  }
}
