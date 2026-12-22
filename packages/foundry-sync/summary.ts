import { molterraFoundryOrigin, requirePilotOrigin } from './hosted-origin.ts';

export interface PilotSummary {
  status: 'summary' | 'insufficient_data' | 'refused';
  text: string;
}

interface LogicParameters {
  requestKind: 'category_counts';
  groceriesCount: 0 | 1;
}

export type PilotLogic = (parameters: LogicParameters) => Promise<string>;

// Counts of one are allowed solely for this isolated fixture with one synthetic purchase.
export async function summarizeSyntheticPilot(
  groceriesCount: number,
  request: unknown,
  runLogic?: PilotLogic,
): Promise<PilotSummary> {
  if (request !== 'category_counts') {
    return { status: 'refused', text: 'This pilot provides aggregate summaries only.' };
  }
  if (groceriesCount !== 0 && groceriesCount !== 1) {
    throw new Error('The synthetic fixture must have zero or one eligible groceries contribution.');
  }
  const expected: PilotSummary = groceriesCount === 0
    ? { status: 'insufficient_data', text: 'There are no eligible synthetic contributions to summarize.' }
    : { status: 'summary', text: 'The synthetic pilot has one approved groceries contribution.' };
  if (!runLogic) return expected;

  const text = await runLogic({ requestKind: request, groceriesCount });
  if (text !== expected.text) throw new Error('The hosted AIP summary failed its expected-output evaluation.');
  return { status: expected.status, text };
}

interface HostedLogicConfig {
  origin: string;
  ontology: string;
  queryApiName: string;
  token: string;
}

// Calls an already-published read-only Logic function through Foundry's Execute Query (v2) API.
export function createHostedPilotLogic(config: HostedLogicConfig, send: typeof fetch = fetch): PilotLogic {
  const origin = requirePilotOrigin(config.origin);
  if (!/^[A-Za-z0-9][A-Za-z0-9_.-]*$/.test(config.ontology)
      || !/^[A-Za-z][A-Za-z0-9_-]*(?:\.[A-Za-z][A-Za-z0-9_-]*)*$/.test(config.queryApiName) || !config.token.trim()) {
    throw new Error('Set FOUNDRY_PILOT_ONTOLOGY, FOUNDRY_PILOT_AIP_QUERY and FOUNDRY_PILOT_TOKEN.');
  }
  const url = new URL(`/api/v2/ontologies/${config.ontology}/queries/${config.queryApiName}/execute`, origin);
  return async ({ groceriesCount, requestKind }) => {
    if ((groceriesCount !== 0 && groceriesCount !== 1) || requestKind !== 'category_counts') {
      throw new Error('Invalid synthetic AIP query parameters.');
    }
    const response = await send(url, {
      method: 'POST', redirect: 'error', signal: AbortSignal.timeout(60_000),
      headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + config.token },
      body: JSON.stringify({ parameters: { groceriesCount, requestKind } }),
    });
    if (!response.ok) throw new Error(`Foundry AIP query failed (HTTP ${response.status}).`);
    const body: unknown = await response.json().catch(() => {
      throw new Error('The hosted AIP query returned invalid JSON.');
    });
    if (body === null || typeof body !== 'object' || !('value' in body) || typeof body.value !== 'string') {
      throw new Error('The hosted AIP query must return a string.');
    }
    return body.value;
  };
}

// The runner constructs this adapter only in explicit hosted mode.
export function hostedPilotLogicFromEnv(env: NodeJS.ProcessEnv = process.env): PilotLogic {
  return createHostedPilotLogic({
    origin: env.FOUNDRY_PILOT_ORIGIN ?? molterraFoundryOrigin,
    ontology: env.FOUNDRY_PILOT_ONTOLOGY ?? '',
    queryApiName: env.FOUNDRY_PILOT_AIP_QUERY ?? '',
    token: env.FOUNDRY_PILOT_TOKEN ?? '',
  });
}
