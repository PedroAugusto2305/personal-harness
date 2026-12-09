import { useEffect, useState } from "react";
import type { CoreClient } from "./core";
import type { StoredArtifact } from "./artifacts";

/**
 * v1.15.0: a lista de cópias de artefatos que o núcleo guarda, compartilhada por todas as telas
 * (painel, tela de Artefatos, cartões). Pergunta ao núcleo a cada 5 s enquanto alguém usa.
 */
interface Snapshot {
  items: StoredArtifact[];
  /** Já veio a primeira resposta. */
  loaded: boolean;
  error: string | null;
}

let snapshot: Snapshot = { items: [], loaded: false, error: null };
const listeners = new Set<(s: Snapshot) => void>();
let timer: number | null = null;
let current: CoreClient | null = null;

async function fetchNow(client: CoreClient, atualizar = false): Promise<void> {
  try {
    const body = await client.artifacts(atualizar);
    snapshot = { items: body.itens, loaded: true, error: null };
  } catch (cause) {
    snapshot = { ...snapshot, loaded: true, error: String(cause) };
  }
  listeners.forEach((fn) => fn(snapshot));
}

/** Pede ao núcleo para ler os transcripts agora (botão "Procurar de novo"). */
export const refreshArtifacts = (): Promise<void> => (current ? fetchNow(current, true) : Promise.resolve());

export function useArtifacts(client: CoreClient | null): Snapshot {
  const [state, setState] = useState(snapshot);
  useEffect(() => {
    if (!client) return;
    listeners.add(setState);
    if (current !== client || timer === null) {
      current = client;
      if (timer !== null) window.clearInterval(timer);
      void fetchNow(client);
      timer = window.setInterval(() => current && void fetchNow(current), 5000);
    } else setState(snapshot);
    return () => {
      listeners.delete(setState);
      if (listeners.size === 0 && timer !== null) {
        window.clearInterval(timer);
        timer = null;
      }
    };
  }, [client]);
  return state;
}
