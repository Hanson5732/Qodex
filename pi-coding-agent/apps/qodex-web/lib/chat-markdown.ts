const separatorRow = /\|(?:[ \t]*:?-+:?[ \t]*\|)+/;

function expandTableLine(line: string): string {
	if (!/^ {0,3}\|/.test(line) || !line.trimEnd().endsWith("|")) return line;

	const separator = line.match(separatorRow);
	if (!separator) return line;
	const pipesPerRow = [...separator[0].matchAll(/\|/g)].length;
	const pipes = [...line.matchAll(/\\.|(\|)/g)].filter((match) => match[1]);
	if (pipes.length < 2 * pipesPerRow || pipes.length % pipesPerRow !== 0) return line;
	if (line.slice(pipes[pipes.length - 1].index + 1).trim()) return line;

	const rows: string[] = [];
	for (let i = 0; i < pipes.length; i += pipesPerRow) {
		const start = pipes[i].index;
		const end = pipes[i + pipesPerRow - 1].index + 1;
		if (i > 0 && !/^[ \t]+$/.test(line.slice(pipes[i - 1].index + 1, start))) return line;
		rows.push(line.slice(start, end));
	}
	if (rows[1] !== separator[0]) return line;

	return ["", ...rows, ""].join("\n");
}

export function normalizeChatMarkdown(text: string): string {
	let fence: string | undefined;
	return text
		.split(/(\r?\n)/)
		.map((line) => {
			const delimiter = line.match(/^ {0,3}(`{3,}|~{3,})(.*)$/);
			if (delimiter) {
				const [, marker, info] = delimiter;
				if (!fence) {
					fence = marker;
				} else if (marker[0] === fence[0] && marker.length >= fence.length && !info.trim()) {
					fence = undefined;
				}
				return line;
			}
			return fence ? line : expandTableLine(line);
		})
		.join("");
}
