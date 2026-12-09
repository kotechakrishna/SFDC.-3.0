/**
 * Data for the "Credit approved by Finance" Visualforce email (UFRS Account 30): the approved Credit
 * Management Detail (credit segment, limit, group, risk class, score, validity, block, rules), the
 * Account's Payment Terms per Sales Area / Company Code and its credit limits. The Payment Terms and
 * credit rows come from AccountApprovalEmailController so they match the approver email exactly.
 *
 * without sharing: the email is rendered as the user who finished the approval and goes to other users
 * (account approvers, CSR) who may not see every field. It is a fixed, read-only summary of one record,
 * so every query is WITH SYSTEM_MODE on purpose (same reason as AccountApprovalEmailController).
 * Nothing is written. Account "(Old)" retired fields are never read.
 */
public without sharing class FinanceApprovalNoticeController {
  public Id cmdId { get; set; }

  private Credit_Management_Detail__c cmd;
  private Boolean cmdLoaded = false;
  private AccountApprovalEmailController rowSource;

  private Credit_Management_Detail__c cmd() {
    if (!cmdLoaded) {
      cmdLoaded = true;
      if (cmdId != null) {
        // toLabel: picklists are shown by their label, never the API value
        List<Credit_Management_Detail__c> found = [
          SELECT
            Id,
            CurrencyIsoCode,
            Account__c,
            Account__r.Name,
            Account__r.AccountNumber,
            toLabel(Credit_Segment__c),
            Limit_Defined__c,
            toLabel(Credit_Group__c),
            toLabel(Risk_Class__c),
            Score__c,
            Valid_To__c,
            Credit_Block__c,
            toLabel(Check_Rule__c),
            toLabel(Rules__c)
          FROM Credit_Management_Detail__c
          WHERE Id = :cmdId
          WITH SYSTEM_MODE
        ];
        cmd = found.isEmpty() ? null : found[0];
      }
    }
    return cmd;
  }

  /** Account-level rows are built by the approver-email controller (one query per list, cached). */
  private AccountApprovalEmailController source() {
    if (rowSource == null) {
      rowSource = new AccountApprovalEmailController();
      rowSource.accountId = cmd() == null ? null : cmd().Account__c;
    }
    return rowSource;
  }

  private static String text(Object v) {
    return v == null || String.valueOf(v).trim() == '' ? '-' : String.valueOf(v);
  }

  // ---------------------------------------------------------------- header

  public Id getAccountId() {
    return cmd() == null ? null : cmd().Account__c;
  }

  public String getAccountName() {
    return cmd() == null || cmd().Account__r == null ? null : cmd().Account__r.Name;
  }

  /** SAP customer number; "-" when the account has none yet. */
  public String getSapCustomer() {
    return cmd() == null || cmd().Account__r == null
      ? '-'
      : text(cmd().Account__r.AccountNumber);
  }

  /** Date the notice is generated (right after the Finance approval), e.g. "20 Nov 2026". */
  public String getApprovalDate() {
    return formatDate(Date.today());
  }

  // ---------------------------------------------------------------- approved credit record

  public String getCreditSegment() {
    return cmd() == null ? '-' : text(cmd().Credit_Segment__c);
  }

  /** "USD 1,250,000.00"; "-" when no limit. */
  public String getCreditLimit() {
    Credit_Management_Detail__c c = cmd();
    if (c == null || c.Limit_Defined__c == null) {
      return '-';
    }
    return text(c.CurrencyIsoCode) +
      ' ' +
      AccountApprovalEmailController.fmt(c.Limit_Defined__c, 2);
  }

  public String getCreditGroup() {
    return cmd() == null ? '-' : text(cmd().Credit_Group__c);
  }

  public String getRiskClass() {
    return cmd() == null ? '-' : text(cmd().Risk_Class__c);
  }

  public String getScore() {
    return cmd() == null ? '-' : text(cmd().Score__c);
  }

  public String getValidTo() {
    return cmd() == null ? '-' : formatDate(cmd().Valid_To__c);
  }

  /** Credit_Block__c is a checkbox: Yes / No. */
  public String getCreditBlock() {
    return cmd() != null && cmd().Credit_Block__c == true ? 'Yes' : 'No';
  }

  public String getCheckRule() {
    return cmd() == null ? '-' : text(cmd().Check_Rule__c);
  }

  public String getRules() {
    return cmd() == null ? '-' : text(cmd().Rules__c);
  }

  // ---------------------------------------------------------------- account rows (shared builders)

  /** Payment Terms per active Sales Area and per Company Code. */
  public List<AccountApprovalEmailController.Row> getPaymentTermRows() {
    return cmd() == null
      ? new List<AccountApprovalEmailController.Row>()
      : source().paymentTermRows();
  }

  /** Requested credit limit and the account's other SAP credit limits (the approved one is shown above). */
  public List<AccountApprovalEmailController.Row> getCreditLimitRows() {
    return cmd() == null
      ? new List<AccountApprovalEmailController.Row>()
      : source().creditLimitRows(cmd().Id);
  }

  // ---------------------------------------------------------------- helpers

  /** Fixed English format independent of the user locale: "20 Nov 2026". */
  @TestVisible
  private static String formatDate(Date d) {
    return d == null
      ? '-'
      : Datetime.newInstance(d, Time.newInstance(0, 0, 0, 0)).format('d MMM yyyy');
  }
}