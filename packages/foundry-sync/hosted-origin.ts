export const molterraFoundryOrigin = 'https://molterra.palantirfoundry.com';

export function requirePilotOrigin(origin: string): string {
  if (origin !== molterraFoundryOrigin && origin !== molterraFoundryOrigin + '/') {
    throw new Error('The hosted pilot requires the Molterra Foundry origin.');
  }
  return molterraFoundryOrigin;
}
