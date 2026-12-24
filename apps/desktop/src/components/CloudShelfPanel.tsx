import { useEffect, useRef, useState } from 'react';
import { CheckCircle2, Download, Library, ShieldAlert } from 'lucide-react';
import type { UiLocale } from '../lib/uiLocale';
import { getCloudShelfStrings } from '../lib/cloudShelfStrings';
import {
  cloudShelfDisplayTitle,
  cloudShelfKey,
  DesktopCloudShelfRestoreController,
  formatStorageSize,
  type CloudShelfItem,
  type DesktopCloudShelfSnapshot,
  type ShelfItemRestoreState,
} from '../lib/cloudShelfRestore';

export interface CloudShelfPanelProps {
  items: CloudShelfItem[];
  uiLocale: UiLocale;
  backgroundColor: string;
  surfaceColor: string;
  textColor: string;
  secondaryTextColor: string;
  accentColor: string;
  availableFreeDiskBytes?: number;
  controller?: DesktopCloudShelfRestoreController;
}

const DEFAULT_DESKTOP_FREE_DISK_BYTES = 4 * 1024 * 1024 * 1024; // 4 GiB

function statusLabelFor(
  state: ShelfItemRestoreState,
  strings: ReturnType<typeof getCloudShelfStrings>,
): string {
  switch (state) {
    case 'installed':
      return strings.installedBadge;
    case 'queued':
    case 'restoring':
      return strings.restoringBadge;
    case 'failed':
      return strings.failedBadge;
    default:
      return strings.cloudOnlyBadge;
  }
}

export function CloudShelfPanel({
  items,
  uiLocale,
  backgroundColor,
  surfaceColor,
  textColor,
  secondaryTextColor,
  accentColor,
  availableFreeDiskBytes = DEFAULT_DESKTOP_FREE_DISK_BYTES,
  controller: externalController,
}: CloudShelfPanelProps) {
  const s = getCloudShelfStrings(uiLocale);
  const ownedControllerRef = useRef<DesktopCloudShelfRestoreController | null>(null);
  if (!externalController && !ownedControllerRef.current) {
    ownedControllerRef.current = new DesktopCloudShelfRestoreController({
      availableFreeDiskBytes,
    });
  }
  const controller = externalController ?? ownedControllerRef.current!;

  const [snapshot, setSnapshot] = useState<DesktopCloudShelfSnapshot>(() => {
    controller.syncShelfItems(items, { notify: false });
    return controller.getSnapshot();
  });

  useEffect(() => {
    const unsubscribe = controller.subscribe(setSnapshot);
    controller.syncShelfItems(items);
    return unsubscribe;
  }, [controller, items]);

  const hasSelection = snapshot.selectedKeys.length > 0;
  const showLowSpaceWarning = !snapshot.hasEnoughDiskSpace || snapshot.blockedByDiskGuard;

  return (
    <section
      aria-label={s.shelfTitle}
      style={{
        backgroundColor: surfaceColor,
        border: '1px solid rgba(128,128,128,0.2)',
        borderRadius: 8,
        padding: 12,
        display: 'flex',
        flexDirection: 'column',
        gap: 10,
      }}
    >
      <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 8 }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: 6, fontWeight: 700, fontSize: 13 }}>
          <Library size={15} color={accentColor} />
          <span>{s.shelfTitle}</span>
        </div>
        <span
          style={{
            fontSize: 11,
            padding: '2px 8px',
            borderRadius: 999,
            border: `1px solid ${accentColor}`,
            color: accentColor,
            whiteSpace: 'nowrap',
          }}
        >
          <bdi>
            {snapshot.installedCount}/{snapshot.items.length}
          </bdi>
        </span>
      </div>

      <div style={{ fontSize: 12, color: secondaryTextColor, lineHeight: 1.6 }}>
        {s.shelfSubtitle}
      </div>

      {snapshot.items.length === 0 ? (
        <div style={{ fontSize: 12, color: secondaryTextColor }}>{s.emptyShelfMessage}</div>
      ) : (
        <>
          <div style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
            {snapshot.items.map((item) => {
              const key = cloudShelfKey(item.bookId, item.editionId);
              const itemState = snapshot.itemStates[key] ?? 'cloudOnly';
              const isInstalled = itemState === 'installed';
              const isSelected = snapshot.selectedKeys.includes(key);
              const sizeBytes =
                item.uncompressedBytes > 0 ? item.uncompressedBytes : item.compressedBytes;

              return (
                <label
                  key={key}
                  style={{
                    display: 'flex',
                    alignItems: 'flex-start',
                    gap: 8,
                    padding: 8,
                    borderRadius: 6,
                    border: '1px solid rgba(128,128,128,0.18)',
                    backgroundColor,
                    cursor: isInstalled || snapshot.isRestoring ? 'default' : 'pointer',
                  }}
                >
                  <input
                    type="checkbox"
                    checked={isInstalled || isSelected}
                    disabled={isInstalled || snapshot.isRestoring}
                    onChange={() => controller.toggleSelection(key)}
                    style={{ marginTop: 3 }}
                  />
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 2, flex: 1 }}>
                    <span style={{ fontSize: 13, fontWeight: 500 }}>
                      <bdi>{cloudShelfDisplayTitle(item)}</bdi>
                    </span>
                    <span style={{ fontSize: 11, color: secondaryTextColor }}>
                      {statusLabelFor(itemState, s)}
                      {sizeBytes > 0 ? ` • ${formatStorageSize(sizeBytes)}` : ''}
                    </span>
                  </div>
                </label>
              );
            })}
          </div>

          {(hasSelection || snapshot.blockedByDiskGuard) && (
            <div
              role={showLowSpaceWarning ? 'alert' : 'status'}
              style={{
                padding: '8px 10px',
                borderRadius: 6,
                backgroundColor,
                border: showLowSpaceWarning
                  ? '1px solid #d32f2f'
                  : `1px solid ${accentColor}`,
                fontSize: 12,
                display: 'flex',
                flexDirection: 'column',
                gap: 4,
              }}
            >
              {hasSelection && (
                <span>
                  {s.diskGuardSummary(
                    formatStorageSize(snapshot.requiredFreeDiskBytes),
                    formatStorageSize(snapshot.availableFreeDiskBytes),
                  )}
                </span>
              )}
              {showLowSpaceWarning && (
                <div style={{ display: 'flex', alignItems: 'flex-start', gap: 6, color: '#d32f2f' }}>
                  <ShieldAlert size={14} style={{ flexShrink: 0, marginTop: 2 }} />
                  <span>{s.diskGuardInsufficientMessage}</span>
                </div>
              )}
            </div>
          )}

          {snapshot.lastSmartSkippedCount > 0 && hasSelection && (
            <div style={{ fontSize: 12, color: secondaryTextColor }}>
              {s.smartRestoreTrimmedMessage(
                snapshot.selectedKeys.length,
                snapshot.lastSmartSkippedCount,
              )}
            </div>
          )}

          {snapshot.lastRestoredCount > 0 && !snapshot.isRestoring && (
            <div style={{ display: 'flex', alignItems: 'center', gap: 6, fontSize: 12, color: accentColor }}>
              <CheckCircle2 size={14} />
              <span>{s.restoreCompletedMessage(snapshot.lastRestoredCount)}</span>
            </div>
          )}

          {snapshot.lastRestoreCancelled && !snapshot.isRestoring && (
            <div style={{ fontSize: 12, color: secondaryTextColor }}>
              {s.restoreCancelledMessage}
            </div>
          )}

          <div style={{ display: 'flex', flexWrap: 'wrap', gap: 8 }}>
            <button
              type="button"
              disabled={snapshot.isRestoring || snapshot.missingCount === 0}
              onClick={() => controller.planSmartRestore()}
              style={{
                padding: '7px 10px',
                borderRadius: 6,
                border: `1px solid ${accentColor}`,
                background: 'transparent',
                color: accentColor,
                fontFamily: 'var(--font-ui)',
                fontSize: 12,
                cursor: snapshot.isRestoring || snapshot.missingCount === 0 ? 'not-allowed' : 'pointer',
                opacity: snapshot.isRestoring || snapshot.missingCount === 0 ? 0.55 : 1,
              }}
            >
              {s.smartRestoreLabel}
            </button>

            {snapshot.missingCount > 0 && (
              <button
                type="button"
                disabled={snapshot.isRestoring}
                onClick={() => controller.selectAllMissing()}
                style={{
                  padding: '7px 10px',
                  borderRadius: 6,
                  border: '1px solid rgba(128,128,128,0.3)',
                  background: 'transparent',
                  color: textColor,
                  fontFamily: 'var(--font-ui)',
                  fontSize: 12,
                  cursor: snapshot.isRestoring ? 'not-allowed' : 'pointer',
                }}
              >
                {s.selectAllMissingLabel}
              </button>
            )}

            {hasSelection && (
              <button
                type="button"
                disabled={snapshot.isRestoring}
                onClick={() => controller.clearSelection()}
                style={{
                  padding: '7px 10px',
                  borderRadius: 6,
                  border: '1px solid rgba(128,128,128,0.3)',
                  background: 'transparent',
                  color: secondaryTextColor,
                  fontFamily: 'var(--font-ui)',
                  fontSize: 12,
                  cursor: snapshot.isRestoring ? 'not-allowed' : 'pointer',
                }}
              >
                {s.clearSelectionLabel}
              </button>
            )}

            {!snapshot.isRestoring ? (
              <button
                type="button"
                disabled={!hasSelection || !snapshot.hasEnoughDiskSpace}
                onClick={() => void controller.restoreSelected()}
                style={{
                  display: 'inline-flex',
                  alignItems: 'center',
                  gap: 6,
                  padding: '7px 12px',
                  borderRadius: 6,
                  border: 'none',
                  backgroundColor: accentColor,
                  color: '#ffffff',
                  fontFamily: 'var(--font-ui)',
                  fontSize: 12,
                  fontWeight: 600,
                  opacity: !hasSelection || !snapshot.hasEnoughDiskSpace ? 0.55 : 1,
                  cursor: !hasSelection || !snapshot.hasEnoughDiskSpace ? 'not-allowed' : 'pointer',
                }}
              >
                <Download size={13} />
                <span>{s.restoreSelectedLabel}</span>
              </button>
            ) : (
              <button
                type="button"
                onClick={() => controller.cancelRestore()}
                style={{
                  padding: '7px 12px',
                  borderRadius: 6,
                  border: '1px solid #d32f2f',
                  background: 'transparent',
                  color: '#d32f2f',
                  fontFamily: 'var(--font-ui)',
                  fontSize: 12,
                  cursor: 'pointer',
                }}
              >
                {s.cancelRestoreLabel}
              </button>
            )}
          </div>
        </>
      )}
    </section>
  );
}
