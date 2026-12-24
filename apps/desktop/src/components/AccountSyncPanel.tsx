import { useEffect, useState } from 'react';
import {
  ArrowRightLeft,
  CheckCircle2,
  Cloud,
  Download,
  Laptop,
  LogOut,
  RefreshCw,
  ShieldAlert,
  Trash2,
  User,
  X,
} from 'lucide-react';
import { getUiStrings, type UiLocale } from '../lib/uiLocale';
import type {
  AccountSyncState,
  DesktopAccountSyncEngine,
} from '../lib/accountSyncEngine';
import { CloudShelfPanel } from './CloudShelfPanel';

export interface AccountSyncPanelProps {
  open: boolean;
  onClose: () => void;
  engine: DesktopAccountSyncEngine;
  state: AccountSyncState;
  uiLocale: UiLocale;
  backgroundColor: string;
  surfaceColor: string;
  textColor: string;
  secondaryTextColor: string;
  accentColor: string;
}

export function AccountSyncPanel({
  open,
  onClose,
  engine,
  state,
  uiLocale,
  backgroundColor,
  surfaceColor,
  textColor,
  secondaryTextColor,
  accentColor,
}: AccountSyncPanelProps) {
  const t = getUiStrings(uiLocale);
  const [emailInput, setEmailInput] = useState(state.otpEmail || state.email || '');
  const [otpInput, setOtpInput] = useState('');
  const [deleteConfirmed, setDeleteConfirmed] = useState(false);
  const [deleteOtpInput, setDeleteOtpInput] = useState('');

  useEffect(() => {
    if (open && state.mode === 'authenticatedSynced' && state.devices.length === 0 && !state.busy) {
      void engine.refreshDevices();
    }
  }, [open, state.mode, state.devices.length, state.busy, engine]);

  if (!open) return null;

  const modeLabel = state.deviceRevoked
    ? t.modeSignInNeeded
    : state.mode === 'authenticatedSynced'
      ? t.modeSynced
      : state.mode === 'authenticatedLocalOnly'
        ? t.modeLocalOnly
        : t.modeGuest;

  const syncPhaseLabel =
    state.syncPhase === 'pushing'
      ? t.syncPhasePushing
      : state.syncPhase === 'pulling'
        ? t.syncPhasePulling
        : state.syncPhase === 'recoveringSnapshot'
          ? t.syncPhaseRecovering
          : state.syncPhase === 'synced'
            ? t.syncPhaseSynced
            : state.syncPhase === 'error'
              ? t.syncPhaseError
              : t.syncPhaseIdle;

  const errorMessage =
    state.errorKind === 'invalidInput'
      ? t.errorInvalidInput
      : state.errorKind === 'authFailed'
        ? t.errorAuthFailed
        : state.errorKind === 'networkError'
          ? t.errorNetwork
          : state.errorKind === 'syncFailed'
            ? t.errorSyncFailed
            : null;

  const exportStatusText =
    state.exportRecord?.status === 'ready'
      ? t.exportStatusReady
      : state.exportRecord?.status === 'failed'
        ? t.exportStatusFailed
        : state.exportRecord?.status === 'expired'
          ? t.exportStatusExpired
          : state.exportRecord
            ? t.exportStatusQueued
            : null;

  const handleDeleteAccount = async () => {
    if (!deleteConfirmed) return;
    const result = await engine.deleteAccount();
    if (result === 'deleted') {
      setDeleteConfirmed(false);
      setDeleteOtpInput('');
    }
  };

  return (
    <div
      role="dialog"
      aria-modal="true"
      aria-label={t.accountPanelTitle}
      dir={t.dir}
      style={{
        position: 'fixed',
        inset: 0,
        backgroundColor: 'rgba(0, 0, 0, 0.35)',
        zIndex: 50,
        display: 'flex',
        justifyContent: 'flex-end',
      }}
      onClick={onClose}
    >
      <div
        style={{
          width: 'min(420px, 92vw)',
          height: '100%',
          backgroundColor,
          color: textColor,
          fontFamily: 'var(--font-ui)',
          padding: 18,
          overflowY: 'auto',
          boxSizing: 'border-box',
          display: 'flex',
          flexDirection: 'column',
          gap: 14,
          boxShadow: '0 8px 28px rgba(0, 0, 0, 0.28)',
        }}
        onClick={(e) => e.stopPropagation()}
      >
        <div
          style={{
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'space-between',
            paddingBottom: 10,
            borderBottom: '1px solid rgba(128,128,128,0.22)',
          }}
        >
          <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
            <User size={18} color={accentColor} />
            <strong style={{ fontSize: 15 }}>{t.accountPanelTitle}</strong>
          </div>
          <button
            type="button"
            aria-label={t.closeLabel}
            onClick={onClose}
            style={{
              background: 'transparent',
              border: '1px solid rgba(128,128,128,0.3)',
              borderRadius: 6,
              color: textColor,
              padding: 4,
              cursor: 'pointer',
              display: 'inline-flex',
              alignItems: 'center',
            }}
          >
            <X size={15} />
          </button>
        </div>

        <div
          style={{
            backgroundColor: surfaceColor,
            border: '1px solid rgba(128,128,128,0.2)',
            borderRadius: 8,
            padding: 12,
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'space-between',
            gap: 10,
          }}
        >
          <div style={{ display: 'flex', flexDirection: 'column', gap: 2 }}>
            <span style={{ fontSize: 12, color: secondaryTextColor }}>{modeLabel}</span>
            {state.email && (
              <strong style={{ fontSize: 13 }}>
                <bdi>{state.email}</bdi>
              </strong>
            )}
          </div>
          <span
            style={{
              fontSize: 12,
              padding: '3px 8px',
              borderRadius: 999,
              border: `1px solid ${accentColor}`,
              color: accentColor,
              whiteSpace: 'nowrap',
            }}
          >
            {modeLabel}
          </span>
        </div>

        {state.deviceRevoked && (
          <div
            role="alert"
            style={{
              backgroundColor: surfaceColor,
              border: '1px solid #d32f2f',
              borderRadius: 8,
              padding: 12,
              display: 'flex',
              flexDirection: 'column',
              gap: 6,
            }}
          >
            <div style={{ display: 'flex', alignItems: 'center', gap: 6, color: '#d32f2f', fontWeight: 700, fontSize: 13 }}>
              <ShieldAlert size={16} />
              <span>{t.deviceRevokedTitle}</span>
            </div>
            <div style={{ fontSize: 12, color: secondaryTextColor, lineHeight: 1.6 }}>
              {t.deviceRevokedBody}
            </div>
          </div>
        )}

        {state.accountDeleted && (
          <div
            role="status"
            style={{
              backgroundColor: surfaceColor,
              border: `1px solid ${accentColor}`,
              borderRadius: 8,
              padding: 12,
              display: 'flex',
              flexDirection: 'column',
              gap: 8,
            }}
          >
            <div style={{ display: 'flex', alignItems: 'center', gap: 6, color: accentColor, fontWeight: 700, fontSize: 13 }}>
              <CheckCircle2 size={16} />
              <span>{t.accountDeletedTitle}</span>
            </div>
            <div style={{ fontSize: 12, color: secondaryTextColor, lineHeight: 1.65 }}>
              {t.accountDeletedBody}
            </div>
            <button
              type="button"
              onClick={() => engine.dismissAccountDeletedNotice()}
              style={{
                alignSelf: 'flex-start',
                padding: '6px 10px',
                borderRadius: 6,
                border: 'none',
                backgroundColor: accentColor,
                color: '#ffffff',
                fontFamily: 'var(--font-ui)',
                fontSize: 12,
                cursor: 'pointer',
              }}
            >
              {t.accountDeletedDismissButton}
            </button>
          </div>
        )}

        {errorMessage && (
          <div
            role="alert"
            style={{
              backgroundColor: surfaceColor,
              border: '1px solid rgba(211,47,47,0.45)',
              borderRadius: 8,
              padding: 10,
              fontSize: 12,
              color: '#d32f2f',
            }}
          >
            {errorMessage}
          </div>
        )}

        {state.mode === 'guest' && (
          <section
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
            <div style={{ fontWeight: 700, fontSize: 14 }}>{t.signInTitle}</div>
            <div style={{ fontSize: 12, color: secondaryTextColor, lineHeight: 1.6 }}>
              {t.signInDescription}
            </div>

            {!state.otpRequested ? (
              <form
                onSubmit={(e) => {
                  e.preventDefault();
                  void engine.requestOtp(emailInput);
                }}
                style={{ display: 'flex', flexDirection: 'column', gap: 8 }}
              >
                <label style={{ fontSize: 12, color: secondaryTextColor }}>
                  {t.emailLabel}
                  <input
                    type="email"
                    dir="ltr"
                    value={emailInput}
                    onChange={(e) => setEmailInput(e.target.value)}
                    placeholder={t.emailPlaceholder}
                    style={{
                      width: '100%',
                      marginTop: 4,
                      padding: '7px 10px',
                      borderRadius: 6,
                      border: '1px solid rgba(128,128,128,0.3)',
                      backgroundColor,
                      color: textColor,
                      fontFamily: 'var(--font-ui)',
                      fontSize: 13,
                      boxSizing: 'border-box',
                    }}
                  />
                </label>
                <button
                  type="submit"
                  disabled={state.busy}
                  style={{
                    padding: '8px 12px',
                    borderRadius: 6,
                    border: 'none',
                    backgroundColor: accentColor,
                    color: '#ffffff',
                    fontFamily: 'var(--font-ui)',
                    fontSize: 13,
                    cursor: state.busy ? 'wait' : 'pointer',
                  }}
                >
                  {t.sendCodeButton}
                </button>
              </form>
            ) : (
              <form
                onSubmit={(e) => {
                  e.preventDefault();
                  void engine.verifyOtp(state.otpEmail || emailInput, otpInput).then((ok) => {
                    if (ok) setOtpInput('');
                  });
                }}
                style={{ display: 'flex', flexDirection: 'column', gap: 8 }}
              >
                <div style={{ fontSize: 12, color: secondaryTextColor }}>
                  <bdi>{state.otpEmail || emailInput}</bdi>
                </div>
                <label style={{ fontSize: 12, color: secondaryTextColor }}>
                  {t.verificationCodeLabel}
                  <input
                    type="text"
                    inputMode="numeric"
                    dir="ltr"
                    value={otpInput}
                    onChange={(e) => setOtpInput(e.target.value)}
                    placeholder={t.verificationCodePlaceholder}
                    style={{
                      width: '100%',
                      marginTop: 4,
                      padding: '7px 10px',
                      borderRadius: 6,
                      border: '1px solid rgba(128,128,128,0.3)',
                      backgroundColor,
                      color: textColor,
                      fontFamily: 'var(--font-ui)',
                      fontSize: 13,
                      boxSizing: 'border-box',
                    }}
                  />
                </label>
                <div style={{ display: 'flex', gap: 8 }}>
                  <button
                    type="submit"
                    disabled={state.busy}
                    style={{
                      flex: 1,
                      padding: '8px 12px',
                      borderRadius: 6,
                      border: 'none',
                      backgroundColor: accentColor,
                      color: '#ffffff',
                      fontFamily: 'var(--font-ui)',
                      fontSize: 13,
                      cursor: state.busy ? 'wait' : 'pointer',
                    }}
                  >
                    {t.verifyAndSignInButton}
                  </button>
                  <button
                    type="button"
                    disabled={state.busy}
                    onClick={() => void engine.signOut()}
                    style={{
                      padding: '8px 10px',
                      borderRadius: 6,
                      border: '1px solid rgba(128,128,128,0.3)',
                      background: 'transparent',
                      color: textColor,
                      fontFamily: 'var(--font-ui)',
                      fontSize: 12,
                      cursor: 'pointer',
                    }}
                  >
                    {t.changeEmailButton}
                  </button>
                </div>
              </form>
            )}
          </section>
        )}

        {state.mode === 'authenticatedLocalOnly' && (
          <section
            style={{
              backgroundColor: surfaceColor,
              border: `1px solid ${accentColor}`,
              borderRadius: 8,
              padding: 12,
              display: 'flex',
              flexDirection: 'column',
              gap: 10,
            }}
          >
            <div style={{ display: 'flex', alignItems: 'center', gap: 6, fontWeight: 700, fontSize: 14 }}>
              <ArrowRightLeft size={16} color={accentColor} />
              <span>{t.guestMigrationTitle}</span>
            </div>
            <div style={{ fontSize: 12, color: secondaryTextColor, lineHeight: 1.65 }}>
              {t.guestMigrationDescriptionPrefix}
              <bdi>{state.pendingGuestItemCount}</bdi>
              {t.guestMigrationDescriptionSuffix}
            </div>
            {state.migrationStatus === 'inProgress' && (
              <div style={{ fontSize: 12, color: accentColor }}>
                {t.guestMigrationProgressPrefix}
                <bdi>
                  {state.migratedCount}/{state.totalMigrationCount}
                </bdi>
              </div>
            )}
            <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
              <button
                type="button"
                disabled={state.busy}
                onClick={() => void engine.migrateGuestData()}
                style={{
                  padding: '8px 12px',
                  borderRadius: 6,
                  border: 'none',
                  backgroundColor: accentColor,
                  color: '#ffffff',
                  fontFamily: 'var(--font-ui)',
                  fontSize: 13,
                  cursor: state.busy ? 'wait' : 'pointer',
                }}
              >
                {state.migrationStatus === 'inProgress'
                  ? t.guestMigrationResumeButton
                  : t.guestMigrationMoveButton}
              </button>
              <button
                type="button"
                disabled={state.busy}
                onClick={() => engine.keepGuestDataSeparate()}
                style={{
                  padding: '7px 12px',
                  borderRadius: 6,
                  border: '1px solid rgba(128,128,128,0.35)',
                  background: 'transparent',
                  color: textColor,
                  fontFamily: 'var(--font-ui)',
                  fontSize: 12,
                  cursor: 'pointer',
                }}
              >
                {t.guestMigrationKeepSeparateButton}
              </button>
            </div>
          </section>
        )}

        {state.mode === 'authenticatedSynced' && (
          <>
            <section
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
              <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
                <div style={{ display: 'flex', alignItems: 'center', gap: 6, fontWeight: 700, fontSize: 14 }}>
                  <Cloud size={16} color={accentColor} />
                  <span>{t.syncHeading}</span>
                </div>
                {state.syncPhase === 'synced' && <CheckCircle2 size={16} color={accentColor} />}
              </div>
              <div style={{ fontSize: 12, color: secondaryTextColor }}>{syncPhaseLabel}</div>
              {state.lastConflictCount > 0 && (
                <div style={{ fontSize: 12, color: accentColor }}>
                  {t.syncConflictNoticePrefix}
                  <bdi>{state.lastConflictCount}</bdi>
                  {t.syncConflictNoticeSuffix}
                </div>
              )}
              <button
                type="button"
                disabled={state.busy}
                onClick={() => void engine.syncNow()}
                style={{
                  display: 'inline-flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  gap: 6,
                  padding: '8px 12px',
                  borderRadius: 6,
                  border: 'none',
                  backgroundColor: accentColor,
                  color: '#ffffff',
                  fontFamily: 'var(--font-ui)',
                  fontSize: 13,
                  cursor: state.busy ? 'wait' : 'pointer',
                }}
              >
                <RefreshCw size={14} />
                <span>{t.syncNowButton}</span>
              </button>
            </section>

            {!state.deviceRevoked && (
              <CloudShelfPanel
                items={state.cloudShelf}
                uiLocale={uiLocale}
                backgroundColor={backgroundColor}
                surfaceColor={surfaceColor}
                textColor={textColor}
                secondaryTextColor={secondaryTextColor}
                accentColor={accentColor}
              />
            )}

            <section
              style={{
                backgroundColor: surfaceColor,
                border: '1px solid rgba(128,128,128,0.2)',
                borderRadius: 8,
                padding: 12,
                display: 'flex',
                flexDirection: 'column',
                gap: 8,
              }}
            >
              <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
                <div style={{ display: 'flex', alignItems: 'center', gap: 6, fontWeight: 700, fontSize: 13 }}>
                  <Laptop size={15} color={accentColor} />
                  <span>{t.devicesHeading}</span>
                </div>
                <button
                  type="button"
                  disabled={state.busy}
                  onClick={() => void engine.refreshDevices()}
                  style={{
                    background: 'transparent',
                    border: 'none',
                    color: accentColor,
                    fontFamily: 'var(--font-ui)',
                    fontSize: 12,
                    cursor: 'pointer',
                  }}
                >
                  {t.devicesRefreshButton}
                </button>
              </div>
              {state.devices.length === 0 ? (
                <div style={{ fontSize: 12, color: secondaryTextColor }}>{t.devicesEmpty}</div>
              ) : (
                state.devices.map((device) => (
                  <div
                    key={device.device_id}
                    style={{
                      display: 'flex',
                      alignItems: 'center',
                      justifyContent: 'space-between',
                      gap: 8,
                      padding: 8,
                      borderRadius: 6,
                      border: '1px solid rgba(128,128,128,0.18)',
                    }}
                  >
                    <div style={{ display: 'flex', flexDirection: 'column', gap: 2 }}>
                      <span style={{ fontSize: 13 }}>
                        <bdi>{device.device_name}</bdi>
                      </span>
                      <span style={{ fontSize: 11, color: secondaryTextColor }}>
                        {device.is_current ? t.deviceCurrentBadge : device.platform}
                      </span>
                    </div>
                    <button
                      type="button"
                      disabled={state.busy}
                      aria-label={t.deviceRevokeButton}
                      onClick={() => void engine.revokeDevice(device.device_id)}
                      style={{
                        display: 'inline-flex',
                        alignItems: 'center',
                        gap: 4,
                        padding: '4px 8px',
                        borderRadius: 6,
                        border: '1px solid rgba(128,128,128,0.3)',
                        background: 'transparent',
                        color: textColor,
                        fontFamily: 'var(--font-ui)',
                        fontSize: 11,
                        cursor: 'pointer',
                      }}
                    >
                      <Trash2 size={12} />
                      <span>{t.deviceRevokeButton}</span>
                    </button>
                  </div>
                ))
              )}
            </section>
          </>
        )}

        {state.mode !== 'guest' && (
          <>
            <section
              style={{
                backgroundColor: surfaceColor,
                border: '1px solid rgba(128,128,128,0.2)',
                borderRadius: 8,
                padding: 12,
                display: 'flex',
                flexDirection: 'column',
                gap: 8,
              }}
            >
              <div style={{ display: 'flex', alignItems: 'center', gap: 6, fontWeight: 700, fontSize: 13 }}>
                <Download size={14} color={accentColor} />
                <span>{t.exportSectionTitle}</span>
              </div>
              <div style={{ fontSize: 12, color: secondaryTextColor, lineHeight: 1.6 }}>
                {t.exportSectionDesc}
              </div>

              {exportStatusText && (
                <div
                  style={{
                    padding: '7px 10px',
                    borderRadius: 6,
                    backgroundColor,
                    border: '1px solid rgba(128,128,128,0.18)',
                    fontSize: 12,
                    display: 'flex',
                    flexDirection: 'column',
                    gap: 3,
                  }}
                >
                  <span>{exportStatusText}</span>
                  {state.exportRecord?.expires_at && (
                    <span style={{ fontSize: 11, color: secondaryTextColor }}>
                      {t.exportExpiresPrefix} {new Date(state.exportRecord.expires_at).toLocaleString()}
                    </span>
                  )}
                </div>
              )}

              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 8 }}>
                <button
                  type="button"
                  disabled={state.exportBusy}
                  onClick={() => void engine.requestDataExport()}
                  style={{
                    padding: '7px 12px',
                    borderRadius: 6,
                    border: 'none',
                    backgroundColor: accentColor,
                    color: '#ffffff',
                    fontFamily: 'var(--font-ui)',
                    fontSize: 12,
                    cursor: state.exportBusy ? 'wait' : 'pointer',
                  }}
                >
                  {t.exportRequestButton}
                </button>
                {state.exportRecord && state.exportRecord.status === 'queued' && (
                  <button
                    type="button"
                    disabled={state.exportBusy}
                    onClick={() => void engine.refreshDataExportStatus()}
                    style={{
                      padding: '7px 12px',
                      borderRadius: 6,
                      border: `1px solid ${accentColor}`,
                      background: 'transparent',
                      color: accentColor,
                      fontFamily: 'var(--font-ui)',
                      fontSize: 12,
                      cursor: state.exportBusy ? 'wait' : 'pointer',
                    }}
                  >
                    {t.exportRefreshButton}
                  </button>
                )}
                {state.exportRecord?.status === 'ready' && state.exportRecord.download_url && (
                  <a
                    href={state.exportRecord.download_url}
                    target="_blank"
                    rel="noopener noreferrer"
                    style={{
                      display: 'inline-flex',
                      alignItems: 'center',
                      gap: 6,
                      padding: '7px 12px',
                      borderRadius: 6,
                      border: `1px solid ${accentColor}`,
                      color: accentColor,
                      textDecoration: 'none',
                      fontFamily: 'var(--font-ui)',
                      fontSize: 12,
                      fontWeight: 600,
                    }}
                  >
                    <Download size={13} />
                    <span>{t.exportDownloadButton}</span>
                  </a>
                )}
              </div>
            </section>

            <section
              style={{
                backgroundColor: surfaceColor,
                border: '1px solid rgba(211,47,47,0.4)',
                borderRadius: 8,
                padding: 12,
                display: 'flex',
                flexDirection: 'column',
                gap: 8,
              }}
            >
              <div style={{ display: 'flex', alignItems: 'center', gap: 6, fontWeight: 700, fontSize: 13, color: '#d32f2f' }}>
                <Trash2 size={14} />
                <span>{t.deleteSectionTitle}</span>
              </div>
              <div style={{ fontSize: 12, color: secondaryTextColor, lineHeight: 1.65 }}>
                {t.deleteDisclosureBody}
              </div>

              {!state.deleteReauthRequired ? (
                <>
                  <label
                    style={{
                      display: 'flex',
                      alignItems: 'flex-start',
                      gap: 8,
                      fontSize: 12,
                      cursor: 'pointer',
                    }}
                  >
                    <input
                      type="checkbox"
                      checked={deleteConfirmed}
                      disabled={state.deleteBusy}
                      onChange={(e) => setDeleteConfirmed(e.target.checked)}
                    />
                    <span>{t.deleteConfirmCheckbox}</span>
                  </label>
                  <button
                    type="button"
                    disabled={!deleteConfirmed || state.deleteBusy}
                    onClick={() => void handleDeleteAccount()}
                    style={{
                      padding: '8px 12px',
                      borderRadius: 6,
                      border: 'none',
                      backgroundColor: '#d32f2f',
                      color: '#ffffff',
                      fontFamily: 'var(--font-ui)',
                      fontSize: 12,
                      fontWeight: 600,
                      opacity: !deleteConfirmed || state.deleteBusy ? 0.55 : 1,
                      cursor: !deleteConfirmed || state.deleteBusy ? 'not-allowed' : 'pointer',
                    }}
                  >
                    {t.deleteAccountButton}
                  </button>
                </>
              ) : (
                <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                  <div style={{ fontSize: 12, color: '#d32f2f', lineHeight: 1.6 }}>
                    {t.deleteReauthNotice}
                  </div>
                  {!state.deleteReauthOtpSent ? (
                    <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
                      <button
                        type="button"
                        disabled={state.deleteBusy}
                        onClick={() => void engine.requestDeleteReauthCode()}
                        style={{
                          padding: '7px 12px',
                          borderRadius: 6,
                          border: 'none',
                          backgroundColor: '#d32f2f',
                          color: '#ffffff',
                          fontFamily: 'var(--font-ui)',
                          fontSize: 12,
                          cursor: state.deleteBusy ? 'wait' : 'pointer',
                        }}
                      >
                        {t.deleteSendCodeButton}
                      </button>
                      <button
                        type="button"
                        disabled={state.deleteBusy}
                        onClick={() => engine.cancelDeleteReauth()}
                        style={{
                          padding: '7px 12px',
                          borderRadius: 6,
                          border: '1px solid rgba(128,128,128,0.35)',
                          background: 'transparent',
                          color: textColor,
                          fontFamily: 'var(--font-ui)',
                          fontSize: 12,
                          cursor: 'pointer',
                        }}
                      >
                        {t.deleteCancelButton}
                      </button>
                    </div>
                  ) : (
                    <form
                      onSubmit={(e) => {
                        e.preventDefault();
                        void engine.verifyDeleteReauthAndDelete(deleteOtpInput).then((ok) => {
                          if (ok) {
                            setDeleteConfirmed(false);
                            setDeleteOtpInput('');
                          }
                        });
                      }}
                      style={{ display: 'flex', flexDirection: 'column', gap: 8 }}
                    >
                      <label style={{ fontSize: 12, color: secondaryTextColor }}>
                        {t.deleteCodeLabel}
                        <input
                          type="text"
                          inputMode="numeric"
                          dir="ltr"
                          value={deleteOtpInput}
                          onChange={(e) => setDeleteOtpInput(e.target.value)}
                          placeholder={t.verificationCodePlaceholder}
                          style={{
                            width: '100%',
                            marginTop: 4,
                            padding: '7px 10px',
                            borderRadius: 6,
                            border: '1px solid rgba(211,47,47,0.45)',
                            backgroundColor,
                            color: textColor,
                            fontFamily: 'var(--font-ui)',
                            fontSize: 13,
                            boxSizing: 'border-box',
                          }}
                        />
                      </label>
                      <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
                        <button
                          type="submit"
                          disabled={state.deleteBusy}
                          style={{
                            padding: '7px 12px',
                            borderRadius: 6,
                            border: 'none',
                            backgroundColor: '#d32f2f',
                            color: '#ffffff',
                            fontFamily: 'var(--font-ui)',
                            fontSize: 12,
                            fontWeight: 600,
                            cursor: state.deleteBusy ? 'wait' : 'pointer',
                          }}
                        >
                          {t.deleteConfirmWithCodeButton}
                        </button>
                        <button
                          type="button"
                          disabled={state.deleteBusy}
                          onClick={() => {
                            setDeleteOtpInput('');
                            engine.cancelDeleteReauth();
                          }}
                          style={{
                            padding: '7px 12px',
                            borderRadius: 6,
                            border: '1px solid rgba(128,128,128,0.35)',
                            background: 'transparent',
                            color: textColor,
                            fontFamily: 'var(--font-ui)',
                            fontSize: 12,
                            cursor: 'pointer',
                          }}
                        >
                          {t.deleteCancelButton}
                        </button>
                      </div>
                    </form>
                  )}
                </div>
              )}
            </section>

            <button
              type="button"
              disabled={state.busy}
              onClick={() => void engine.signOut()}
              style={{
                marginTop: 'auto',
                display: 'inline-flex',
                alignItems: 'center',
                justifyContent: 'center',
                gap: 6,
                padding: '8px 12px',
                borderRadius: 6,
                border: '1px solid rgba(128,128,128,0.35)',
                background: 'transparent',
                color: textColor,
                fontFamily: 'var(--font-ui)',
                fontSize: 13,
                cursor: 'pointer',
              }}
            >
              <LogOut size={14} />
              <span>{t.signOutButton}</span>
            </button>
          </>
        )}
      </div>
    </div>
  );
}
