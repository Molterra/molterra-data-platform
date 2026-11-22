import assert from "node:assert/strict";
import { test } from "node:test";
import { provision } from "./provision.ts";

const settings = { projectId: "202", apiKey: "fixture" };
const target = {
  id: 202, name: "Molterra Consumer Development",
  organization: "01a17111-42d1-0000-37dc-5e82315365e8", is_demo: false,
};

test("the existing Molterra project never reaches the network", async () => {
  let calls = 0;
  await assert.rejects(provision({ ...settings, projectId: "686471" }, async () => {
    calls++;
    throw new Error("unexpected request");
  }), /dedicated/);
  assert.equal(calls, 0);
});

test("a different project name or organization fails before any write", async () => {
  for (const wrongTarget of [{ ...target, name: "Molterra" }, { ...target, organization: "other" }]) {
    const read: typeof fetch = async (_url, request) => {
      assert.equal(request?.method, "GET");
      return Response.json(wrongTarget);
    };
    await assert.rejects(provision(settings, read), /dedicated/);
  }
});

test("pagination cannot forward the admin token to a different origin", async () => {
  const read: typeof fetch = async (url, request) => {
    assert.equal(request?.method, "GET");
    const destination = new URL(String(url));
    assert.equal(destination.host, "us.posthog.com");
    return Response.json(destination.pathname.endsWith("dashboards/")
      ? { results: [], next: "https://example.org/untrusted" }
      : target);
  };
  await assert.rejects(provision(settings, read), /outside the selected project/);
});

test("a partial run resumes and a completed run performs only reads", async () => {
  type Entity = { id: number; name: string; tags: string[] };
  let dashboard: Entity | undefined;
  const saved: Entity[] = [];
  const attachedQueries: { kind: string; source: { series: { event: string }[] } }[] = [];
  let writes = 0;
  let stopOnce = true;
  const mock: typeof fetch = async (url, options) => {
    const path = new URL(String(url)).pathname.replace("/api/projects/202/", "");
    if (options?.method === "GET") {
      if (path === "") return Response.json(target);
      if (path === "dashboards/") return Response.json({ results: dashboard ? [dashboard] : [], next: null });
      if (path === "dashboards/4/") return Response.json({ ...dashboard, tiles: saved.map(insight => ({ insight })) });
    }
    writes++;
    const body = JSON.parse(String(options?.body));
    if (path === "dashboards/") {
      dashboard = { ...body, id: 4 };
      return Response.json(dashboard);
    }
    if (path === "insights/") {
      assert.deepEqual(body.dashboards, [4]);
      if (stopOnce && saved.length === 1) {
        stopOnce = false;
        return new Response(null, { status: 503 });
      }
      saved.push({ ...body, id: saved.length + 1 });
      attachedQueries.push(body.query);
      return Response.json(saved.at(-1));
    }
    throw new Error(`Unexpected path ${path}`);
  };
  await assert.rejects(provision(settings, mock), /HTTP 503/);
  assert.equal(saved.length, 1);
  assert.equal(await provision(settings, mock), "https://us.posthog.com/project/202/dashboard/4");
  assert.equal(saved.length, 3);
  assert.deepEqual(attachedQueries[0]?.source.series.map(step => step.event), ["offer_created", "reward_credited"]);
  const previousWrites = writes;
  await provision(settings, mock);
  assert.equal(writes, previousWrites);
});
