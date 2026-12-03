import type { Agent, AgentDraft } from "../types";
import { tipoOf } from "./agentType";

/** O rascunho de edição de um agente (v1.9.0: fora da tela de Agentes, que carrega sob demanda). */
export const toDraft = (agent: Agent): AgentDraft => ({
  name: agent.name,
  description: agent.description,
  pain: agent.pain ?? "",
  cli: agent.cli,
  model: agent.model,
  account: agent.account,
  folder: agent.folder,
  connectors: agent.connectors ?? "",
  color: agent.color,
  prompt: agent.prompt,
  args: agent.args ?? "",
  env: agent.env ?? "",
  command: agent.command ?? "",
  tipo: tipoOf(agent),
});
