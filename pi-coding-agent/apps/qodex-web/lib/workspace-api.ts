export type JsonObject = Record<string, unknown>;
export function object(value: unknown): JsonObject {
	return value !== null && typeof value === "object" && !Array.isArray(value) ? (value as JsonObject) : {};
}
export function array(value: unknown): unknown[] {
	return Array.isArray(value) ? value : [];
}
export function text(value: unknown): string {
	return typeof value === "string" ? value : value == null ? "" : String(value);
}
export function pretty(value: unknown): string {
	return JSON.stringify(value, null, 2);
}
export async function api(path: string, options?: RequestInit): Promise<JsonObject> {
	const response = await fetch(`/api/services/${path}`, { ...options, cache: "no-store" });
	const data: unknown = await response.json();
	if (!response.ok)
		throw new Error(`${response.status} · ${pretty(object(data).detail ?? object(data).error ?? data)}`);
	return object(data);
}
export function post(path: string, body: unknown): Promise<JsonObject> {
	return api(path, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(body) });
}
export type StatusDomain = "review" | "bank" | "assembly";
const REVIEW_STATUS: Record<string, string> = {
	NOT_REVIEWED: "未审校",
	PASS: "审校通过",
	NEEDS_REVISION: "需要修订",
	UNRESOLVED: "审校未完成",
};
const BANK_STATUS: Record<string, string> = {
	STORED: "已入库",
	NOT_STORED: "未入库",
	OUTDATED: "版本已过期",
	NOT_CONFIGURED: "未配置数据库",
};
const ASSEMBLY_STATUS: Record<string, string> = {
	STRUCTURAL_PASS: "已生成",
	NEEDS_QUESTIONS: "题量不足",
	UNRESOLVED: "待人工复核",
	INVALID_REQUEST: "需求有误",
	TOOL_ERROR: "服务异常",
};
// 同一个状态码在不同流程里含义不同，例如 UNRESOLVED 在审校里是“没审完”，在组卷里是“等人工复核”。
// 调用方传 domain 取对应措辞；不传时用合并表兜底。
const GENERIC_STATUS: Record<string, string> = {
	...REVIEW_STATUS,
	...BANK_STATUS,
	...ASSEMBLY_STATUS,
};
export function statusLabel(status: unknown, domain?: StatusDomain): string {
	const code = text(status);
	if (!code) return "";
	const labels =
		domain === "review" ? REVIEW_STATUS : domain === "bank" ? BANK_STATUS : domain === "assembly" ? ASSEMBLY_STATUS : GENERIC_STATUS;
	return labels[code] ?? `未识别状态（${code}）`;
}
export function difficultyLabel(value: unknown): string {
	const labels: Record<string, string> = { easy: "简单", medium: "中等", hard: "困难" };
	const code = text(value);
	return labels[code] ?? code;
}
export function badgeClass(status: unknown): string {
	return status === "STRUCTURAL_PASS" || status === "PASS"
		? "green"
		: status === "NEEDS_QUESTIONS" || status === "INVALID_REQUEST"
			? "amber"
			: "gray";
}
export function historyUrl(id: string, suffix = ""): string {
	return `assembly/v1/exam-assembly/history/${encodeURIComponent(id)}${suffix}`;
}
export function parseModelSelection(value: string): { provider: string; modelId: string } | undefined {
	const separator = value.indexOf("/");
	if (separator <= 0 || separator === value.length - 1) return undefined;
	return { provider: value.slice(0, separator), modelId: value.slice(separator + 1) };
}
export function validateQuotas(
	count: number,
	points: number,
	topics: { name: string; count: number }[],
	difficulties: number[],
): string {
	if (!Number.isInteger(count) || count < 1 || count > 100 || !Number.isInteger(points) || points < 1)
		return "题数须为 1–100 的整数，每题分值须为正整数。";
	if (
		!topics.length ||
		topics.some((t) => !t.name.trim() || !Number.isInteger(t.count) || t.count < 0) ||
		new Set(topics.map((t) => t.name.trim())).size !== topics.length
	)
		return "知识点名称须非空且不重复，配额须为非负整数。";
	if (
		difficulties.some((n) => !Number.isInteger(n) || n < 0) ||
		difficulties.reduce((a, b) => a + b, 0) !== count ||
		topics.reduce((a, b) => a + b.count, 0) !== count
	)
		return "知识点配额与难度配额都必须分别等于题目总数。";
	return "";
}
