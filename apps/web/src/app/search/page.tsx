import React from 'react';
import { WebSearchClient } from '../../components/WebSearchClient';
import { parseWebSearchRouteParams } from '../../lib/webSearch';

interface SearchPageProps {
  searchParams: Promise<{
    q?: string | string[];
    mode?: string | string[];
    limit?: string | string[];
    verified?: string | string[];
  }>;
}

export default async function SearchPage({ searchParams }: SearchPageProps) {
  const resolved = await searchParams;
  const parsed = parseWebSearchRouteParams(resolved);

  return (
    <WebSearchClient
      initialQuery={parsed.query}
      initialMode={parsed.mode}
      initialLimit={parsed.limit}
      initialPrintVerifiedOnly={parsed.isPrintVerifiedOnly}
    />
  );
}
