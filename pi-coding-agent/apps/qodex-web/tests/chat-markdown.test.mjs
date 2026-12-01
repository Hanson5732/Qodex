import assert from "node:assert/strict";
import { test } from "node:test";
import { createElement } from "react";
import { renderToStaticMarkup } from "react-dom/server";
import Markdown from "react-markdown";
import remarkGfm from "remark-gfm";
import { normalizeChatMarkdown } from "../lib/chat-markdown.ts";

const header = "| # | task_id | question_id | version | 审校结论 | review_id | 入库结果 |";
const divider = "|---|---|---|---|---|---|---|";
const firstRow = "| 1 | task-1 | authored-1 | 1 | PASS | review-1 | STORED，record_id=abde72bc-91e0-41fe-b865-2aa92719149e |";
const secondRow = "| 2 | task-2 | authored-2 | 1 | PASS | review-2 | STORED，record_id=d5b431d7-cbf4-45d9-9b85-cb272fa558cf |";
const table = [header, divider, firstRow, secondRow].join("\n");
const flattened = [header, divider, firstRow, secondRow].join(" ");

test("renders a flattened seven-column review table after surrounding prose", () => {
	const input = `审校完成\n${flattened}\n共两道题`;
	const html = renderToStaticMarkup(
		createElement(Markdown, { remarkPlugins: [remarkGfm] }, normalizeChatMarkdown(input)),
	);
	assert.match(html, /<table>/);
	assert.equal((html.match(/<th>/g) ?? []).length, 7);
	assert.equal((html.match(/<td>/g) ?? []).length, 14);
	assert.match(html, /<td>STORED，record_id=d5b431d7-cbf4-45d9-9b85-cb272fa558cf<\/td>/);
	assert.match(html, /<p>共两道题<\/p>/);
});

test("preserves multiline tables, fenced code, and ordinary pipe text", () => {
	for (const input of [table, `~~~md\n${flattened}\n~~~`, `\x60\x60\x60md\n${flattened}\n\x60\x60\x60`, "| ordinary | pipe text |"]) {
		assert.equal(normalizeChatMarkdown(input), input);
	}
});

test("preserves empty cells and escaped pipes when restoring row breaks", () => {
	const input = "| A | B | | :--- | ---: | | left \\| right | |";
	assert.equal(normalizeChatMarkdown(input).trim(), ["| A | B |", "| :--- | ---: |", "| left \\| right | |"].join("\n"));
});
