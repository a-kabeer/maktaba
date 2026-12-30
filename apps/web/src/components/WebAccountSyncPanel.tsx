'use client';

import React, { useState } from 'react';
import Link from 'next/link';
import {
  AlertTriangle,
  BookMarked,
  Bookmark,
  CheckCircle2,
  Download,
  Globe,
  KeyRound,
  Lock,
  LogOut,
  Mail,
  RefreshCw,
  Shield,
  Smartphone,
  Trash2,
  X,
} from 'lucide-react';
import type {
  WebAccountStateSnapshot,
  WebAccountSyncController,
} from '../lib/webAccountState';
import { getWebUiStrings, type WebUiLang } from '../lib/webUiStrings';
import { buildBookDeepLink } from '../lib/reader';

export interface WebAccountSyncPanelProps {
  open: boolean;
  onClose: () => void;
  controller: WebAccountSyncController;
  state: WebAccountStateSnapshot;
  lang: WebUiLang;
  onChangeLang: (lang: WebUiLang) => void;
}

type ActiveTab = 'shelf' | 'privacy' | 'devices';

export function WebAccountSyncPanel({
  open,
  onClose,
  controller,
  state,
  lang,
  onChangeLang,
}: WebAccountSyncPanelProps) {
  const [emailInput, setEmailInput] = useState(state.pendingEmail);
  const [codeInput, setCodeInput] = useState('');
  const [activeTab, setActiveTab] = useState<ActiveTab>('shelf');
  const [deleteConfirmed, setDeleteConfirmed] = useState(false);
  const [deleteCodeInput, setDeleteCodeInput] = useState('');

  if (!open) {
    return null;
  }

  const t = getWebUiStrings(lang);

  const handleRequestCode = async (e: React.FormEvent) => {
    e.preventDefault();
    await controller.requestEmailOtp(emailInput);
  };

  const handleVerifyCode = async (e: React.FormEvent) => {
    e.preventDefault();
    const ok = await controller.verifyEmailOtp(codeInput);
    if (ok) {
      setCodeInput('');
    }
  };

  const handleDeleteAccount = async () => {
    if (!deleteConfirmed) {
      return;
    }
    const result = await controller.deleteAccount();
    if (result === 'deleted') {
      setDeleteConfirmed(false);
      setDeleteCodeInput('');
    }
  };

  const handleVerifyDeleteReauth = async (e: React.FormEvent) => {
    e.preventDefault();
    const ok = await controller.verifyDeleteReauthAndDelete(deleteCodeInput);
    if (ok) {
      setDeleteConfirmed(false);
      setDeleteCodeInput('');
    }
  };

  const errorText =
    state.lastErrorCode === 'INVALID_EMAIL'
      ? t.errorInvalidEmail
      : state.lastErrorCode &&
          state.lastErrorCode !== 'DEVICE_REVOKED' &&
          state.lastErrorCode !== 'ACCOUNT_DELETED' &&
          state.lastErrorCode !== 'REAUTH_REQUIRED'
        ? t.errorGeneric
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

  return (
    <div
      role="dialog"
      aria-modal="true"
      aria-label={t.drawerTitle}
      dir={t.dir}
      style={{
        position: 'fixed',
        inset: 0,
        zIndex: 50,
        backgroundColor: 'rgba(0, 0, 0, 0.45)',
        display: 'flex',
        justifyContent: t.dir === 'rtl' ? 'flex-start' : 'flex-end',
      }}
      onClick={onClose}
    >
      <aside
        onClick={(e) => e.stopPropagation()}
        style={{
          width: 'min(420px, 100vw)',
          height: '100vh',
          overflowY: 'auto',
          backgroundColor: 'var(--mk-surface)',
          color: 'var(--mk-text-primary)',
          padding: 20,
          fontFamily: t.uiFont,
          display: 'flex',
          flexDirection: 'column',
          gap: 16,
          boxShadow: '0 8px 32px rgba(0,0,0,0.22)',
        }}
      >
        <div
          style={{
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'space-between',
            borderBottom: '1px solid var(--mk-footnote-bg)',
            paddingBottom: 12,
          }}
        >
          <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
            <Shield size={18} color="var(--mk-accent)" />
            <h2 style={{ margin: 0, fontSize: 17 }}>{t.drawerTitle}</h2>
          </div>
          <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
            <label
              style={{
                display: 'inline-flex',
                alignItems: 'center',
                gap: 4,
                fontSize: 12,
              }}
            >
              <Globe size={14} color="var(--mk-text-secondary)" />
              <select
                aria-label="Language"
                value={lang}
                onChange={(e) => onChangeLang(e.target.value as WebUiLang)}
                style={{
                  border: '1px solid var(--mk-footnote-bg)',
                  borderRadius: 6,
                  backgroundColor: 'var(--mk-footnote-bg)',
                  color: 'var(--mk-text-primary)',
                  padding: '3px 6px',
                  fontFamily: t.uiFont,
                  fontSize: 12,
                }}
              >
                <option value="ur">اردو</option>
                <option value="ar">العربية</option>
                <option value="en">English</option>
              </select>
            </label>
            <button
              type="button"
              onClick={onClose}
              aria-label={t.closeLabel}
              style={{
                border: 'none',
                backgroundColor: 'var(--mk-footnote-bg)',
                color: 'var(--mk-text-primary)',
                borderRadius: 6,
                padding: 6,
                cursor: 'pointer',
                display: 'inline-flex',
              }}
            >
              <X size={16} />
            </button>
          </div>
        </div>

        <div
          style={{
            fontSize: 12,
            padding: '8px 12px',
            borderRadius: 8,
            backgroundColor: 'var(--mk-footnote-bg)',
            color: 'var(--mk-text-secondary)',
          }}
        >
          {t.onlineOnlyNotice}
        </div>

        {errorText && (
          <div
            role="alert"
            style={{
              padding: '10px 12px',
              borderRadius: 8,
              backgroundColor: 'rgba(239, 83, 80, 0.12)',
              color: '#c62828',
              fontSize: 13,
            }}
          >
            {errorText}
          </div>
        )}

        {state.status === 'revoked' && (
          <section
            style={{
              padding: 16,
              borderRadius: 10,
              backgroundColor: 'var(--mk-footnote-bg)',
              display: 'grid',
              gap: 10,
            }}
          >
            <div style={{ display: 'flex', alignItems: 'center', gap: 8, color: '#c62828' }}>
              <AlertTriangle size={18} />
              <strong>{t.revokedTitle}</strong>
            </div>
            <p style={{ margin: 0, fontSize: 13, color: 'var(--mk-text-secondary)', lineHeight: 1.7 }}>
              {t.revokedBody}
            </p>
            <button
              type="button"
              onClick={() => controller.resetRevokedToGuest()}
              style={{
                padding: '10px 14px',
                borderRadius: 8,
                border: 'none',
                backgroundColor: 'var(--mk-accent)',
                color: 'var(--mk-on-accent)',
                cursor: 'pointer',
                fontFamily: t.uiFont,
                fontSize: 13,
                fontWeight: 600,
              }}
            >
              {t.signInAgainButton}
            </button>
          </section>
        )}

        {state.status === 'deleted' && (
          <section
            style={{
              padding: 16,
              borderRadius: 10,
              backgroundColor: 'var(--mk-footnote-bg)',
              display: 'grid',
              gap: 10,
            }}
          >
            <div style={{ display: 'flex', alignItems: 'center', gap: 8, color: 'var(--mk-accent)' }}>
              <CheckCircle2 size={18} />
              <strong>{t.deletedTitle}</strong>
            </div>
            <p style={{ margin: 0, fontSize: 13, color: 'var(--mk-text-secondary)', lineHeight: 1.7 }}>
              {t.deletedBody}
            </p>
            <button
              type="button"
              onClick={() => controller.resetDeletedToGuest()}
              style={{
                padding: '10px 14px',
                borderRadius: 8,
                border: 'none',
                backgroundColor: 'var(--mk-accent)',
                color: 'var(--mk-on-accent)',
                cursor: 'pointer',
                fontFamily: t.uiFont,
                fontSize: 13,
                fontWeight: 600,
              }}
            >
              {t.deletedBackToGuestButton}
            </button>
          </section>
        )}

        {state.status === 'guest' && (
          <section style={{ display: 'grid', gap: 14 }}>
            <div>
              <h3 style={{ margin: '0 0 6px', fontSize: 16 }}>{t.guestHeading}</h3>
              <p style={{ margin: 0, fontSize: 13, color: 'var(--mk-text-secondary)', lineHeight: 1.7 }}>
                {t.guestSubtitle}
              </p>
            </div>

            {!state.pendingChallengeId ? (
              <form onSubmit={handleRequestCode} style={{ display: 'grid', gap: 10 }}>
                <label style={{ fontSize: 13, display: 'grid', gap: 6 }}>
                  <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6 }}>
                    <Mail size={14} />
                    {t.emailLabel}
                  </span>
                  <input
                    type="email"
                    required
                    dir="ltr"
                    placeholder={t.emailPlaceholder}
                    value={emailInput}
                    onChange={(e) => setEmailInput(e.target.value)}
                    style={{
                      padding: '10px 12px',
                      borderRadius: 8,
                      border: '1px solid var(--mk-footnote-bg)',
                      backgroundColor: 'var(--mk-bg)',
                      color: 'var(--mk-text-primary)',
                      fontFamily: 'var(--mk-font-english)',
                      fontSize: 14,
                    }}
                  />
                </label>
                <button
                  type="submit"
                  disabled={state.busy}
                  style={{
                    padding: '10px 14px',
                    borderRadius: 8,
                    border: 'none',
                    backgroundColor: 'var(--mk-accent)',
                    color: 'var(--mk-on-accent)',
                    cursor: state.busy ? 'wait' : 'pointer',
                    fontFamily: t.uiFont,
                    fontSize: 14,
                    fontWeight: 600,
                    opacity: state.busy ? 0.7 : 1,
                  }}
                >
                  {t.sendCodeButton}
                </button>
              </form>
            ) : (
              <form onSubmit={handleVerifyCode} style={{ display: 'grid', gap: 10 }}>
                <div style={{ fontSize: 12, color: 'var(--mk-text-secondary)' }} dir="ltr">
                  {state.pendingEmail}
                </div>
                <label style={{ fontSize: 13, display: 'grid', gap: 6 }}>
                  <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6 }}>
                    <KeyRound size={14} />
                    {t.codeLabel}
                  </span>
                  <input
                    type="text"
                    inputMode="numeric"
                    maxLength={6}
                    required
                    dir="ltr"
                    placeholder={t.codePlaceholder}
                    value={codeInput}
                    onChange={(e) => setCodeInput(e.target.value)}
                    style={{
                      padding: '10px 12px',
                      borderRadius: 8,
                      border: '1px solid var(--mk-footnote-bg)',
                      backgroundColor: 'var(--mk-bg)',
                      color: 'var(--mk-text-primary)',
                      fontFamily: 'var(--mk-font-english)',
                      fontSize: 16,
                      letterSpacing: 4,
                    }}
                  />
                </label>
                <button
                  type="submit"
                  disabled={state.busy}
                  style={{
                    padding: '10px 14px',
                    borderRadius: 8,
                    border: 'none',
                    backgroundColor: 'var(--mk-accent)',
                    color: 'var(--mk-on-accent)',
                    cursor: state.busy ? 'wait' : 'pointer',
                    fontFamily: t.uiFont,
                    fontSize: 14,
                    fontWeight: 600,
                    opacity: state.busy ? 0.7 : 1,
                  }}
                >
                  {t.verifySignInButton}
                </button>
                <button
                  type="button"
                  onClick={() => controller.signOut()}
                  style={{
                    padding: '8px 12px',
                    borderRadius: 8,
                    border: '1px solid var(--mk-footnote-bg)',
                    backgroundColor: 'transparent',
                    color: 'var(--mk-text-secondary)',
                    cursor: 'pointer',
                    fontFamily: t.uiFont,
                    fontSize: 12,
                  }}
                >
                  {t.changeEmailButton}
                </button>
              </form>
            )}
          </section>
        )}

        {state.status === 'signed_in' && state.session && (
          <section style={{ display: 'grid', gap: 14 }}>
            <div
              style={{
                padding: 12,
                borderRadius: 10,
                backgroundColor: 'var(--mk-footnote-bg)',
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'space-between',
                gap: 8,
              }}
            >
              <div style={{ minWidth: 0 }}>
                <div
                  dir="ltr"
                  style={{
                    fontFamily: 'var(--mk-font-english)',
                    fontSize: 13,
                    fontWeight: 600,
                    overflow: 'hidden',
                    textOverflow: 'ellipsis',
                  }}
                >
                  {state.session.email}
                </div>
                {state.lastSyncedAt && (
                  <div style={{ fontSize: 11, color: 'var(--mk-text-secondary)', marginTop: 2 }}>
                    {t.syncedStatusPrefix} {new Date(state.lastSyncedAt).toLocaleTimeString()}
                  </div>
                )}
              </div>
              <button
                type="button"
                disabled={state.syncInProgress}
                onClick={() => void controller.syncNow()}
                style={{
                  display: 'inline-flex',
                  alignItems: 'center',
                  gap: 6,
                  padding: '6px 10px',
                  borderRadius: 6,
                  border: '1px solid var(--mk-accent)',
                  backgroundColor: 'var(--mk-surface)',
                  color: 'var(--mk-accent)',
                  cursor: state.syncInProgress ? 'wait' : 'pointer',
                  fontFamily: t.uiFont,
                  fontSize: 12,
                }}
              >
                <RefreshCw size={13} />
                <span>{state.syncInProgress ? t.syncingLabel : t.syncNowButton}</span>
              </button>
            </div>

            <div style={{ display: 'grid', gridTemplateColumns: 'repeat(3, 1fr)', gap: 6 }}>
              {(
                [
                  { id: 'shelf', label: t.tabShelf, icon: BookMarked },
                  { id: 'privacy', label: t.tabPrivacy, icon: Lock },
                  { id: 'devices', label: t.tabDevices, icon: Smartphone },
                ] as const
              ).map((tab) => {
                const Icon = tab.icon;
                const active = activeTab === tab.id;
                return (
                  <button
                    key={tab.id}
                    type="button"
                    onClick={() => setActiveTab(tab.id)}
                    style={{
                      display: 'inline-flex',
                      alignItems: 'center',
                      justifyContent: 'center',
                      gap: 6,
                      padding: '8px 6px',
                      borderRadius: 8,
                      border: 'none',
                      backgroundColor: active ? 'var(--mk-accent)' : 'var(--mk-footnote-bg)',
                      color: active ? 'var(--mk-on-accent)' : 'var(--mk-text-primary)',
                      cursor: 'pointer',
                      fontFamily: t.uiFont,
                      fontSize: 12,
                      fontWeight: active ? 600 : 400,
                    }}
                  >
                    <Icon size={14} />
                    <span>{tab.label}</span>
                  </button>
                );
              })}
            </div>

            {activeTab === 'shelf' && (
              <div style={{ display: 'grid', gap: 12 }}>
                <div
                  style={{
                    padding: '10px 12px',
                    borderRadius: 8,
                    backgroundColor: 'var(--mk-footnote-bg)',
                    fontSize: 12,
                    color: 'var(--mk-text-secondary)',
                    lineHeight: 1.6,
                  }}
                >
                  {t.shelfReadOnlyBanner}
                </div>

                {state.cloudShelf.length === 0 ? (
                  <p style={{ margin: 0, fontSize: 13, color: 'var(--mk-text-secondary)' }}>
                    {t.shelfEmpty}
                  </p>
                ) : (
                  <ul style={{ listStyle: 'none', padding: 0, margin: 0, display: 'grid', gap: 8 }}>
                    {state.cloudShelf.map((item) => (
                      <li
                        key={`${item.bookId}-${item.editionId}`}
                        style={{
                          padding: '10px 12px',
                          borderRadius: 8,
                          backgroundColor: 'var(--mk-bg)',
                          display: 'flex',
                          alignItems: 'center',
                          justifyContent: 'space-between',
                          gap: 8,
                        }}
                      >
                        <span style={{ fontSize: 14, fontWeight: 500 }}>{item.bookId}</span>
                        <Link
                          href={buildBookDeepLink(item.bookId, 1, 1, item.editionId)}
                          onClick={onClose}
                          style={{
                            padding: '4px 10px',
                            borderRadius: 6,
                            backgroundColor: 'var(--mk-accent)',
                            color: 'var(--mk-on-accent)',
                            textDecoration: 'none',
                            fontSize: 12,
                          }}
                        >
                          {t.openReaderLabel}
                        </Link>
                      </li>
                    ))}
                  </ul>
                )}

                <div style={{ borderTop: '1px solid var(--mk-footnote-bg)', paddingTop: 12 }}>
                  <h4
                    style={{
                      margin: '0 0 8px',
                      fontSize: 14,
                      display: 'inline-flex',
                      alignItems: 'center',
                      gap: 6,
                    }}
                  >
                    <Bookmark size={14} color="var(--mk-accent)" />
                    {t.annotationsHeading} ({state.syncedAnnotations.length})
                  </h4>
                  {state.syncedAnnotations.length === 0 ? (
                    <p style={{ margin: 0, fontSize: 12, color: 'var(--mk-text-secondary)' }}>
                      {t.annotationsEmpty}
                    </p>
                  ) : (
                    <ul style={{ listStyle: 'none', padding: 0, margin: 0, display: 'grid', gap: 6 }}>
                      {state.syncedAnnotations.slice(0, 10).map((ann) => (
                        <li
                          key={`${ann.entityType}-${ann.id}`}
                          style={{
                            padding: '8px 10px',
                            borderRadius: 6,
                            backgroundColor: 'var(--mk-bg)',
                            fontSize: 12,
                          }}
                        >
                          <div style={{ fontWeight: 600 }}>{ann.label}</div>
                          <div style={{ fontSize: 11, color: 'var(--mk-text-secondary)' }}>
                            {ann.bookId}
                          </div>
                        </li>
                      ))}
                    </ul>
                  )}
                </div>
              </div>
            )}

            {activeTab === 'privacy' && (
              <div style={{ display: 'grid', gap: 12 }}>
                {(
                  [
                    {
                      key: 'sync_annotations_enabled',
                      title: t.privacyAnnotationsTitle,
                      desc: t.privacyAnnotationsDesc,
                      value: state.preferences.sync_annotations_enabled,
                    },
                    {
                      key: 'sync_history_enabled',
                      title: t.privacyHistoryTitle,
                      desc: t.privacyHistoryDesc,
                      value: state.preferences.sync_history_enabled,
                    },
                    {
                      key: 'remember_downloads_enabled',
                      title: t.privacyDownloadsTitle,
                      desc: t.privacyDownloadsDesc,
                      value: state.preferences.remember_downloads_enabled,
                    },
                  ] as const
                ).map((item) => (
                  <label
                    key={item.key}
                    style={{
                      display: 'flex',
                      alignItems: 'flex-start',
                      justifyContent: 'space-between',
                      gap: 12,
                      padding: 12,
                      borderRadius: 8,
                      backgroundColor: 'var(--mk-bg)',
                      cursor: 'pointer',
                    }}
                  >
                    <div>
                      <div style={{ fontSize: 13, fontWeight: 600 }}>{item.title}</div>
                      <div style={{ fontSize: 12, color: 'var(--mk-text-secondary)', marginTop: 2 }}>
                        {item.desc}
                      </div>
                    </div>
                    <input
                      type="checkbox"
                      checked={item.value}
                      disabled={state.busy}
                      onChange={(e) =>
                        void controller.updatePrivacyPreference({
                          [item.key]: e.target.checked,
                        })
                      }
                    />
                  </label>
                ))}

                <div
                  style={{
                    padding: 12,
                    borderRadius: 8,
                    backgroundColor: 'var(--mk-bg)',
                    border: '1px solid var(--mk-footnote-bg)',
                    display: 'grid',
                    gap: 8,
                  }}
                >
                  <div style={{ display: 'flex', alignItems: 'center', gap: 6, fontSize: 13, fontWeight: 600 }}>
                    <Download size={14} color="var(--mk-accent)" />
                    <span>{t.exportSectionTitle}</span>
                  </div>
                  <p style={{ margin: 0, fontSize: 12, color: 'var(--mk-text-secondary)', lineHeight: 1.6 }}>
                    {t.exportSectionDesc}
                  </p>

                  {exportStatusText && (
                    <div
                      style={{
                        padding: '8px 10px',
                        borderRadius: 6,
                        backgroundColor: 'var(--mk-footnote-bg)',
                        fontSize: 12,
                        display: 'grid',
                        gap: 4,
                      }}
                    >
                      <span>{exportStatusText}</span>
                      {state.exportRecord?.expires_at && (
                        <span style={{ fontSize: 11, color: 'var(--mk-text-secondary)' }}>
                          {t.exportExpiresPrefix} {new Date(state.exportRecord.expires_at).toLocaleString()}
                        </span>
                      )}
                    </div>
                  )}

                  <div style={{ display: 'flex', flexWrap: 'wrap', gap: 8 }}>
                    <button
                      type="button"
                      disabled={state.exportBusy}
                      onClick={() => void controller.requestDataExport()}
                      style={{
                        padding: '7px 12px',
                        borderRadius: 6,
                        border: 'none',
                        backgroundColor: 'var(--mk-accent)',
                        color: 'var(--mk-on-accent)',
                        cursor: state.exportBusy ? 'wait' : 'pointer',
                        fontFamily: t.uiFont,
                        fontSize: 12,
                        fontWeight: 600,
                        opacity: state.exportBusy ? 0.7 : 1,
                      }}
                    >
                      {t.exportRequestButton}
                    </button>

                    {state.exportRecord && state.exportRecord.status === 'queued' && (
                      <button
                        type="button"
                        disabled={state.exportBusy}
                        onClick={() => void controller.refreshDataExportStatus()}
                        style={{
                          padding: '7px 12px',
                          borderRadius: 6,
                          border: '1px solid var(--mk-accent)',
                          backgroundColor: 'transparent',
                          color: 'var(--mk-accent)',
                          cursor: state.exportBusy ? 'wait' : 'pointer',
                          fontFamily: t.uiFont,
                          fontSize: 12,
                        }}
                      >
                        {t.exportRefreshButton}
                      </button>
                    )}

                    {state.exportRecord?.status === 'ready' && state.exportRecord.download_url && (
                      <button
                        type="button"
                        disabled={state.exportBusy}
                        onClick={() => {
                          void controller.downloadDataExport().then((file) => {
                            if (!file) return;
                            const objUrl = URL.createObjectURL(file.blob);
                            const link = document.createElement('a');
                            link.href = objUrl;
                            link.download = file.filename;
                            document.body.appendChild(link);
                            link.click();
                            link.remove();
                            URL.revokeObjectURL(objUrl);
                          });
                        }}
                        style={{
                          display: 'inline-flex',
                          alignItems: 'center',
                          gap: 6,
                          padding: '7px 12px',
                          borderRadius: 6,
                          border: '1px solid var(--mk-accent)',
                          backgroundColor: 'var(--mk-footnote-bg)',
                          color: 'var(--mk-accent)',
                          cursor: state.exportBusy ? 'wait' : 'pointer',
                          fontFamily: t.uiFont,
                          fontSize: 12,
                          fontWeight: 600,
                        }}
                      >
                        <Download size={13} />
                        <span>{t.exportDownloadButton}</span>
                      </button>
                    )}
                  </div>
                </div>

                <div
                  style={{
                    padding: 12,
                    borderRadius: 8,
                    backgroundColor: 'rgba(239, 83, 80, 0.06)',
                    border: '1px solid rgba(198, 40, 40, 0.35)',
                    display: 'grid',
                    gap: 10,
                  }}
                >
                  <div style={{ display: 'flex', alignItems: 'center', gap: 6, fontSize: 13, fontWeight: 600, color: '#c62828' }}>
                    <Trash2 size={14} />
                    <span>{t.deleteSectionTitle}</span>
                  </div>
                  <p style={{ margin: 0, fontSize: 12, color: 'var(--mk-text-secondary)', lineHeight: 1.7 }}>
                    {t.deleteDisclosureBody}
                  </p>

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
                          backgroundColor: '#c62828',
                          color: 'var(--mk-on-accent)',
                          cursor: !deleteConfirmed || state.deleteBusy ? 'not-allowed' : 'pointer',
                          opacity: !deleteConfirmed || state.deleteBusy ? 0.55 : 1,
                          fontFamily: t.uiFont,
                          fontSize: 12,
                          fontWeight: 600,
                        }}
                      >
                        {t.deleteAccountButton}
                      </button>
                    </>
                  ) : (
                    <div style={{ display: 'grid', gap: 8 }}>
                      <p style={{ margin: 0, fontSize: 12, color: '#c62828', lineHeight: 1.6 }}>
                        {t.deleteReauthNotice}
                      </p>

                      {!state.deleteReauthChallengeId ? (
                        <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
                          <button
                            type="button"
                            disabled={state.deleteBusy}
                            onClick={() => void controller.requestDeleteReauthCode()}
                            style={{
                              padding: '8px 12px',
                              borderRadius: 6,
                              border: 'none',
                              backgroundColor: '#c62828',
                              color: 'var(--mk-on-accent)',
                              cursor: state.deleteBusy ? 'wait' : 'pointer',
                              fontFamily: t.uiFont,
                              fontSize: 12,
                              fontWeight: 600,
                            }}
                          >
                            {t.deleteSendCodeButton}
                          </button>
                          <button
                            type="button"
                            disabled={state.deleteBusy}
                            onClick={() => controller.cancelDeleteReauth()}
                            style={{
                              padding: '8px 12px',
                              borderRadius: 6,
                              border: '1px solid var(--mk-footnote-bg)',
                              backgroundColor: 'transparent',
                              color: 'var(--mk-text-secondary)',
                              cursor: 'pointer',
                              fontFamily: t.uiFont,
                              fontSize: 12,
                            }}
                          >
                            {t.deleteCancelButton}
                          </button>
                        </div>
                      ) : (
                        <form onSubmit={handleVerifyDeleteReauth} style={{ display: 'grid', gap: 8 }}>
                          <label style={{ fontSize: 12, display: 'grid', gap: 4 }}>
                            <span>{t.deleteCodeLabel}</span>
                            <input
                              type="text"
                              inputMode="numeric"
                              maxLength={6}
                              required
                              dir="ltr"
                              placeholder={t.codePlaceholder}
                              value={deleteCodeInput}
                              onChange={(e) => setDeleteCodeInput(e.target.value)}
                              style={{
                                padding: '8px 10px',
                                borderRadius: 6,
                                border: '1px solid rgba(198, 40, 40, 0.4)',
                                backgroundColor: 'var(--mk-surface)',
                                color: 'var(--mk-text-primary)',
                                fontFamily: 'var(--mk-font-english)',
                                fontSize: 15,
                                letterSpacing: 4,
                              }}
                            />
                          </label>
                          <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
                            <button
                              type="submit"
                              disabled={state.deleteBusy}
                              style={{
                                padding: '8px 12px',
                                borderRadius: 6,
                                border: 'none',
                                backgroundColor: '#c62828',
                                color: 'var(--mk-on-accent)',
                                cursor: state.deleteBusy ? 'wait' : 'pointer',
                                fontFamily: t.uiFont,
                                fontSize: 12,
                                fontWeight: 600,
                              }}
                            >
                              {t.deleteConfirmWithCodeButton}
                            </button>
                            <button
                              type="button"
                              disabled={state.deleteBusy}
                              onClick={() => {
                                setDeleteCodeInput('');
                                controller.cancelDeleteReauth();
                              }}
                              style={{
                                padding: '8px 12px',
                                borderRadius: 6,
                                border: '1px solid var(--mk-footnote-bg)',
                                backgroundColor: 'transparent',
                                color: 'var(--mk-text-secondary)',
                                cursor: 'pointer',
                                fontFamily: t.uiFont,
                                fontSize: 12,
                              }}
                            >
                              {t.deleteCancelButton}
                            </button>
                          </div>
                        </form>
                      )}
                    </div>
                  )}
                </div>
              </div>
            )}

            {activeTab === 'devices' && (
              <div style={{ display: 'grid', gap: 10 }}>
                <h4 style={{ margin: 0, fontSize: 14 }}>{t.devicesHeading}</h4>
                {state.devices.length === 0 ? (
                  <p style={{ margin: 0, fontSize: 13, color: 'var(--mk-text-secondary)' }}>
                    {t.devicesEmpty}
                  </p>
                ) : (
                  <ul style={{ listStyle: 'none', padding: 0, margin: 0, display: 'grid', gap: 8 }}>
                    {state.devices.map((dev) => {
                      const isCurrent =
                        dev.is_current || dev.device_id === state.session?.deviceId;
                      return (
                        <li
                          key={dev.device_id}
                          style={{
                            padding: '10px 12px',
                            borderRadius: 8,
                            backgroundColor: 'var(--mk-bg)',
                            display: 'flex',
                            alignItems: 'center',
                            justifyContent: 'space-between',
                            gap: 8,
                          }}
                        >
                          <div>
                            <div style={{ fontSize: 13, fontWeight: 600 }}>
                              {dev.device_name}
                              {isCurrent && (
                                <span
                                  style={{
                                    marginInlineStart: 6,
                                    fontSize: 11,
                                    color: 'var(--mk-accent)',
                                  }}
                                >
                                  ({t.currentDeviceBadge})
                                </span>
                              )}
                            </div>
                            <div style={{ fontSize: 11, color: 'var(--mk-text-secondary)' }}>
                              {dev.platform}
                            </div>
                          </div>
                          {!dev.revoked_at && (
                            <button
                              type="button"
                              disabled={state.busy}
                              onClick={() => void controller.revokeDevice(dev.device_id)}
                              style={{
                                padding: '5px 10px',
                                borderRadius: 6,
                                border: '1px solid #c62828',
                                backgroundColor: 'transparent',
                                color: '#c62828',
                                cursor: 'pointer',
                                fontFamily: t.uiFont,
                                fontSize: 11,
                              }}
                            >
                              {t.revokeDeviceButton}
                            </button>
                          )}
                        </li>
                      );
                    })}
                  </ul>
                )}
              </div>
            )}

            <button
              type="button"
              disabled={state.busy}
              onClick={() => void controller.signOut()}
              style={{
                marginTop: 8,
                display: 'inline-flex',
                alignItems: 'center',
                justifyContent: 'center',
                gap: 8,
                padding: '10px 14px',
                borderRadius: 8,
                border: '1px solid var(--mk-footnote-bg)',
                backgroundColor: 'var(--mk-footnote-bg)',
                color: 'var(--mk-text-primary)',
                cursor: 'pointer',
                fontFamily: t.uiFont,
                fontSize: 13,
                fontWeight: 600,
              }}
            >
              <LogOut size={15} />
              <span>{t.signOutButton}</span>
            </button>
          </section>
        )}
      </aside>
    </div>
  );
}
