/**
 * Headless v1.2 contracts for Optional Source-Grounded AI Research Assistant
 * and read-only local MCP server (`MKB-18`).
 *
 * SCOPE GUARDRAIL (`docs/09_feature_acceptance_tickets.md`):
 * Zero menu entries or UI stubs are added to v1.0 / v1.1 applications.
 */

export interface GroundedCitation {
  bookId: string;
  editionId: string;
  volumeNo: number;
  printedPageNo: number;
  passageId: string;
  excerpt: string;
}

export interface GroundedAnswer {
  question: string;
  answerText: string;
  citations: GroundedCitation[];
  modelId: string;
  generatedAtIso: string;
}

export interface GroundedConversationMeta {
  conversationId: string;
  title: string;
  pinned: boolean;
  updatedAtIso: string;
}

export interface GroundedValidationResult {
  valid: boolean;
  reason: 'ok' | 'empty_answer' | 'missing_citations' | 'invalid_citation_coords';
}

/**
 * Enforces the zero-uncited-answer rule for v1.2 AI research responses.
 */
export function validateGroundedAnswer(answer: GroundedAnswer): GroundedValidationResult {
  if (!answer.answerText.trim()) {
    return { valid: false, reason: 'empty_answer' };
  }
  if (!Array.isArray(answer.citations) || answer.citations.length === 0) {
    return { valid: false, reason: 'missing_citations' };
  }
  for (const c of answer.citations) {
    if (
      !c.bookId.trim() ||
      !c.editionId.trim() ||
      !c.passageId.trim() ||
      !Number.isInteger(c.volumeNo) ||
      c.volumeNo < 1 ||
      !Number.isInteger(c.printedPageNo) ||
      c.printedPageNo < 1
    ) {
      return { valid: false, reason: 'invalid_citation_coords' };
    }
  }
  return { valid: true, reason: 'ok' };
}

export function formatGroundedCitationTag(citation: GroundedCitation): string {
  return `[${citation.bookId}:v${citation.volumeNo}/p${citation.printedPageNo}]`;
}
