/**
 * Data for the "Account Approval Request" Visualforce email template (UFRS Account 21): the
 * Account details, commercial and credit information, sales recommendation, links to the
 * account's customer documents and the Accept / Reject mailto links to the AccountApprovalReply
 * email service (see AccountApprovalEmailHandler). Built on the same pattern as
 * QuoteApprovalEmailController.
 *
 * without sharing: the email is rendered by the approval process as the submitting user, and the
 * approver (the recipient) may not see every document or field the submitter sees. The email is a
 * fixed, read-only summary of the one account under approval, so every query is WITH SYSTEM_MODE on
 * purpose (API 67 would otherwise apply the submitter's FLS and fail the whole email on one hidden
 * field). Nothing is written.
 */
public without sharing class AccountApprovalEmailController {
  /** Max files listed in the email; the rest is summarised as "+N more". */
  @TestVisible
  private static final Integer MAX_FILES = 20;
  /** Document type (ContentVersion.ContentVersion__c) that is not a customer document for approvers. */
  private static final String EXCLUDED_DOC_TYPE = 'Customer AQL';

  public Id accountId { get; set; }
  /** Recipient of the approval email (the approver), passed in by the template. */
  public Id approverUserId { get; set; }

  public class Row {
    public String label { get; set; }
    public String value { get; set; }
    Row(String label, Object value) {
      this.label = label;
      this.value = (value == null ||
        String.valueOf(value).trim() == '')
        ? '-'
        : String.valueOf(value);
    }
  }

  public class FileRow {
    public String title { get; set; }
    public String docType { get; set; }
    public String url { get; set; }
  }

  private Account acc;
  private User approver;
  private Boolean approverLoaded = false;
  private ProcessInstanceWorkitem item;
  private Boolean itemLoaded = false;
  private List<ContentVersion> files;
  private List<Sales_Area__c> salesAreas;
  private List<Company_Code_Detail__c> companyCodes;
  private List<Credit_Management_Detail__c> creditLimits;

  private Account account() {
    if (acc == null && accountId != null) {
      // toLabel: picklists are shown by their label, never the API value
      acc = [
        SELECT
          Id,
          Name,
          CurrencyIsoCode,
          Company_Alias_Name__c,
          toLabel(Line_of_Business__c),
          toLabel(Category__c),
          toLabel(Sub_Category__c),
          toLabel(Type),
          toLabel(CSR__c),
          Annual_Volume__c,
          Requested_Release_Quantities__c,
          toLabel(Pack_Out_Required__c),
          toLabel(Pallet_Height__c),
          FOB_Port__c,
          Target_Price_Based_on_FOB_Terms__c,
          toLabel(Storage_Terms_SAP__c),
          Annual_Sales_Value__c,
          Line_of_Credit_Requested__c,
          Approval_Change_Summary__c,
          AccountNumber,
          LastModifiedBy.Name,
          Additional_Comments__c
        FROM Account
        WHERE Id = :accountId
        WITH SYSTEM_MODE
      ];
    }
    return acc;
  }

  /** Sales areas of the account (payment terms / Incoterms live here now). One query, cached. */
  private List<Sales_Area__c> salesAreas() {
    if (salesAreas == null) {
      salesAreas = accountId == null
        ? new List<Sales_Area__c>()
        : [
            SELECT
              Id,
              toLabel(Sales_Org__c),
              toLabel(Distribution_Channel__c),
              toLabel(Division__c),
              toLabel(Payment_Terms__c),
              toLabel(Inco_Terms__c),
              Incoterm_Location__c
            FROM Sales_Area__c
            WHERE Account__c = :accountId AND Deactive__c = false
            WITH SYSTEM_MODE
            ORDER BY Sales_Org__c, Distribution_Channel__c, Division__c, Id
          ];
    }
    return salesAreas;
  }

  /** Company code details of the account (payment terms per company code). One query, cached. */
  private List<Company_Code_Detail__c> companyCodes() {
    if (companyCodes == null) {
      companyCodes = accountId == null
        ? new List<Company_Code_Detail__c>()
        : [
            SELECT Id, toLabel(Company_Code__c), toLabel(Payment_Terms__c)
            FROM Company_Code_Detail__c
            WHERE Account__c = :accountId
            WITH SYSTEM_MODE
            ORDER BY Company_Code__c, Id
          ];
    }
    return companyCodes;
  }

  /** SAP credit limits of the account, one row per credit segment. One query, cached. */
  private List<Credit_Management_Detail__c> creditLimits() {
    if (creditLimits == null) {
      creditLimits = accountId == null
        ? new List<Credit_Management_Detail__c>()
        : [
            SELECT Id, toLabel(Credit_Segment__c), Limit_Defined__c
            FROM Credit_Management_Detail__c
            WHERE Account__c = :accountId AND Limit_Defined__c != NULL
            WITH SYSTEM_MODE
            ORDER BY Credit_Segment__c, Id
          ];
    }
    return creditLimits;
  }

  /** "Sales Area 1000 / 10 / 00" (blank parts skipped). */
  private static String areaName(Sales_Area__c sa) {
    List<String> parts = new List<String>();
    for (String p : new List<String>{
      sa.Sales_Org__c,
      sa.Distribution_Channel__c,
      sa.Division__c
    }) {
      if (String.isNotBlank(p)) {
        parts.add(p);
      }
    }
    return 'Sales Area ' + String.join(parts, ' / ');
  }

  public Account getAccount() {
    return account();
  }

  /**
   * acc-58: a re-approval of an active SAP customer (terms or requested-credit change). The flows write
   * Approval_Change_Summary__c; the email then shows only what changed instead of the whole account.
   */
  public Boolean getIsReapproval() {
    Account a = account();
    return a != null &&
      String.isNotBlank(a.AccountNumber) &&
      String.isNotBlank(a.Approval_Change_Summary__c);
  }

  /** User whose edit started the re-approval (the flows update the account as that user). */
  public String getChangedBy() {
    Account a = account();
    return a == null || a.LastModifiedBy == null ? null : a.LastModifiedBy.Name;
  }

  /** One change for the re-approval email table: Field | Where | Before | After. */
  public class ChangeRow {
    public String field { get; set; }
    public String location { get; set; }
    public String oldValue { get; set; }
    public String newValue { get; set; }
    ChangeRow(String field, String location, String oldValue, String newValue) {
      this.field = field;
      this.location = String.isBlank(location) ? 'Account' : location;
      this.oldValue = String.isBlank(oldValue) ? '-' : oldValue;
      this.newValue = String.isBlank(newValue) ? '-' : newValue;
    }
  }

  /**
   * One row per change in Approval_Change_Summary__c, e.g.
   * "Sales Area 1100/01/00: Payment Terms Z002 → Z035; Incoterms FOB → CIF" gives
   * Payment Terms | Sales Area 1100/01/00 | Z002 - 30 days … | Z035 - 60 days …, and Incoterms | … .
   * Picklist codes are shown with their labels and the requested credit with the account currency.
   */
  public List<ChangeRow> getChangeRows() {
    List<ChangeRow> rows = new List<ChangeRow>();
    Account a = account();
    if (a == null || String.isBlank(a.Approval_Change_Summary__c)) {
      return rows;
    }
    String summary = a.Approval_Change_Summary__c.trim();
    String context = '';
    Integer colon = summary.indexOf(': ');
    if (colon > 0) {
      context = summary.substring(0, colon);
      summary = summary.substring(colon + 2);
    }
    for (String part : summary.split(';')) {
      part = part.trim();
      if (String.isBlank(part)) {
        continue;
      }
      rows.add(changeRow(context, part, a.CurrencyIsoCode));
    }
    return rows;
  }

  private static final String ARROW = ' → ';
  private static final List<String> CHANGE_FIELDS = new List<String>{
    'Payment Terms',
    'Incoterms',
    'Requested credit limit'
  };

  private static ChangeRow changeRow(
    String context,
    String part,
    String currencyCode
  ) {
    String field;
    for (String f : CHANGE_FIELDS) {
      if (part.startsWith(f + ' ')) {
        field = f;
        break;
      }
    }
    // not "arrow": Apex names are case-insensitive and would hide the ARROW constant
    Integer arrowPos = part.indexOf(ARROW);
    if (field == null || arrowPos < 0) {
      // unknown wording: show the raw text as the new value
      return new ChangeRow('Change', context, null, part);
    }
    String oldValue = part.substring(field.length() + 1, arrowPos).trim();
    String newValue = part.substring(arrowPos + ARROW.length()).trim();
    return new ChangeRow(
      field == 'Requested credit limit' ? 'Requested Credit Limit' : field,
      context,
      changeValue(field, context, oldValue, currencyCode),
      changeValue(field, context, newValue, currencyCode)
    );
  }

  private static String changeValue(
    String field,
    String context,
    String value,
    String currencyCode
  ) {
    if (value == '(blank)') {
      return '(empty)';
    }
    if (field == 'Requested credit limit') {
      try {
        return currencyCode + ' ' + fmt(Decimal.valueOf(value), 2);
      } catch (TypeException e) {
        return value;
      }
    }
    Schema.SObjectField source = field == 'Incoterms'
      ? Sales_Area__c.Inco_Terms__c
      : (context.startsWith('Company Code')
          ? Company_Code_Detail__c.Payment_Terms__c
          : Sales_Area__c.Payment_Terms__c);
    for (Schema.PicklistEntry e : source.getDescribe().getPicklistValues()) {
      if (e.getValue() == value) {
        return e.getLabel();
      }
    }
    return value;
  }

  // ---------------------------------------------------------------- greeting

  /** First name of the approver (recipient); falls back to the last name, then "Approver". */
  public String getApproverName() {
    if (!approverLoaded) {
      approverLoaded = true;
      Id uid = approverUserId;
      if (uid == null) {
        // preview / no recipient: the pending work item's actor when it is a user
        ProcessInstanceWorkitem w = workitem();
        uid = w == null ||
          w.ActorId.getSObjectType() != User.SObjectType
          ? null
          : w.ActorId;
      }
      if (uid != null) {
        List<User> us = [
          SELECT FirstName, LastName
          FROM User
          WHERE Id = :uid
          WITH SYSTEM_MODE
        ];
        approver = us.isEmpty() ? null : us[0];
      }
    }
    if (approver == null) {
      return 'Approver';
    }
    return String.isNotBlank(approver.FirstName)
      ? approver.FirstName
      : approver.LastName;
  }

  // ---------------------------------------------------------------- the three sections

  public List<Row> getAccountDetails() {
    Account a = account();
    return new List<Row>{
      new Row('Account Name', a.Name),
      new Row('Alias Company Name', a.Company_Alias_Name__c),
      new Row('Line of Business', a.Line_of_Business__c),
      new Row('Category', a.Category__c),
      new Row('Sub Category', a.Sub_Category__c),
      new Row('Type', a.Type),
      new Row('CSR', a.CSR__c)
    };
  }

  public List<Row> getCommercialInfo() {
    Account a = account();
    List<Row> rows = new List<Row>{
      new Row(
        'Annual Volume',
        a.Annual_Volume__c == null
          ? null
          : fmt(a.Annual_Volume__c, 0) + ' units'
      ),
      new Row(
        'Requested Release Quantities',
        a.Requested_Release_Quantities__c == null
          ? null
          : fmt(a.Requested_Release_Quantities__c, 0) + ' units / quarter'
      ),
      new Row('Pack Out Required', a.Pack_Out_Required__c),
      new Row('Pallet Height', a.Pallet_Height__c)
    };
    // Incoterms are kept per Sales Area (Account.Inco_Terms__c is retired)
    for (Sales_Area__c sa : salesAreas()) {
      rows.add(
        new Row(
          areaName(sa) + ' - Incoterms',
          String.isBlank(sa.Inco_Terms__c)
            ? null
            : sa.Inco_Terms__c +
              (String.isBlank(sa.Incoterm_Location__c)
                ? ''
                : ' (' + sa.Incoterm_Location__c + ')')
        )
      );
    }
    rows.addAll(
      new List<Row>{
      new Row('FOB Port', a.FOB_Port__c),
      new Row(
        'Target Price Based on FOB Terms',
        a.Target_Price_Based_on_FOB_Terms__c == null
          ? null
          : 'USD ' + fmt(a.Target_Price_Based_on_FOB_Terms__c, 2) + ' / unit'
      ),
      // Storage_Terms_SAP__c is the SAP-synced storage terms; Storage_term__c is a different field
      new Row('Storage Terms', a.Storage_Terms_SAP__c)
      }
    );
    return rows;
  }

  /**
   * Payment Terms rows: one per active Sales Area and per Company Code Detail (Account.Payment_Terms__c
   * is retired). Public so other notices (acc-30 Finance approval) reuse the exact same rows; set accountId first.
   */
  public List<Row> paymentTermRows() {
    List<Row> rows = new List<Row>();
    for (Sales_Area__c sa : salesAreas()) {
      rows.add(new Row(areaName(sa) + ' - Payment Terms', sa.Payment_Terms__c));
    }
    for (Company_Code_Detail__c cc : companyCodes()) {
      rows.add(
        new Row(
          'Company Code ' + cc.Company_Code__c + ' - Payment Terms',
          cc.Payment_Terms__c
        )
      );
    }
    return rows;
  }

  /** Requested credit limit (Account) followed by one SAP credit limit row per credit segment; set accountId first. */
  public List<Row> creditLimitRows() {
    return creditLimitRows(null);
  }

  /** Same rows, leaving out one Credit Management Detail (acc-30: the approved one is shown separately). */
  public List<Row> creditLimitRows(Id skipCreditDetailId) {
    Account a = account();
    List<Row> rows = new List<Row>();
    rows.add(
      new Row(
        'Requested credit limit',
        a.Line_of_Credit_Requested__c == null
          ? null
          : a.CurrencyIsoCode + ' ' + fmt(a.Line_of_Credit_Requested__c, 2)
      )
    );
    for (Credit_Management_Detail__c c : creditLimits()) {
      if (c.Id == skipCreditDetailId) {
        continue;
      }
      rows.add(
        new Row(
          'SAP credit limit' +
            (String.isBlank(c.Credit_Segment__c)
              ? ''
              : ' (' + c.Credit_Segment__c + ')'),
          fmt(c.Limit_Defined__c, 2)
        )
      );
    }
    return rows;
  }

  public List<Row> getSalesRecommendation() {
    Account a = account();
    List<Row> rows = new List<Row>();
    // what the change was (re-approval after a Payment Terms / Incoterms change); omitted when blank
    if (String.isNotBlank(a.Approval_Change_Summary__c)) {
      rows.add(new Row('Change requested', a.Approval_Change_Summary__c));
    }
    rows.add(
      new Row(
        'Estimated Annual Sales Value',
        a.Annual_Sales_Value__c == null
          ? null
          : 'USD ' + fmt(a.Annual_Sales_Value__c, 0)
      )
    );
    rows.addAll(paymentTermRows());
    rows.addAll(creditLimitRows());
    rows.add(new Row('Additional Comments', a.Additional_Comments__c));
    return rows;
  }

  // ---------------------------------------------------------------- documents

  /**
   * Latest version of each file linked to the account, newest first, without "Customer AQL"
   * documents. Two queries (links, then versions) instead of a ContentDocumentLink semi-join,
   * because ContentDocumentLink only accepts simple filters.
   */
  private List<ContentVersion> allFiles() {
    if (files == null) {
      files = new List<ContentVersion>();
      if (accountId != null) {
        Set<Id> docIds = new Set<Id>();
        for (ContentDocumentLink l : [
          SELECT ContentDocumentId
          FROM ContentDocumentLink
          WHERE LinkedEntityId = :accountId
          WITH SYSTEM_MODE
        ]) {
          docIds.add(l.ContentDocumentId);
        }
        if (!docIds.isEmpty()) {
          // != also matches files without a document type, which is intended
          files = [
            SELECT
              Id,
              ContentDocumentId,
              Title,
              FileExtension,
              ContentVersion__c
            FROM ContentVersion
            WHERE
              ContentDocumentId IN :docIds
              AND IsLatest = TRUE
              AND ContentVersion__c != :EXCLUDED_DOC_TYPE
            WITH SYSTEM_MODE
            ORDER BY CreatedDate DESC, Id DESC
          ];
        }
      }
    }
    return files;
  }

  public Boolean getHasFiles() {
    return !allFiles().isEmpty();
  }

  /** At most MAX_FILES files with a Lightning link each. */
  public List<FileRow> getFileRows() {
    List<FileRow> out = new List<FileRow>();
    String base = Url.getOrgDomainUrl().toExternalForm();
    for (ContentVersion cv : allFiles()) {
      if (out.size() >= MAX_FILES) {
        break;
      }
      FileRow r = new FileRow();
      r.title =
        cv.Title +
        (String.isBlank(cv.FileExtension) ? '' : '.' + cv.FileExtension);
      r.docType = cv.ContentVersion__c;
      r.url =
        base +
        '/lightning/r/ContentDocument/' +
        cv.ContentDocumentId +
        '/view';
      out.add(r);
    }
    return out;
  }

  public Integer getMoreFiles() {
    return Math.max(0, allFiles().size() - MAX_FILES);
  }

  /** The account's Files related list ("+N more" link). */
  public String getFilesUrl() {
    return Url.getOrgDomainUrl().toExternalForm() +
      '/lightning/r/Account/' +
      accountId +
      '/related/AttachedContentDocuments/view';
  }

  // ---------------------------------------------------------------- approval + links

  /** Pending approval request of the account (for this approver when known). */
  private ProcessInstanceWorkitem workitem() {
    if (!itemLoaded) {
      itemLoaded = true;
      List<ProcessInstanceWorkitem> items = [
        SELECT Id, ActorId
        FROM ProcessInstanceWorkitem
        WHERE
          ProcessInstance.TargetObjectId = :accountId
          AND ProcessInstance.Status = 'Pending'
        WITH SYSTEM_MODE
        ORDER BY CreatedDate DESC
      ];
      for (ProcessInstanceWorkitem w : items) {
        if (approverUserId != null && w.ActorId == approverUserId) {
          item = w;
          break;
        }
      }
      if (item == null && !items.isEmpty()) {
        item = items[0];
      }
    }
    return item;
  }

  public String getWorkitemId() {
    ProcessInstanceWorkitem w = workitem();
    return w == null ? null : String.valueOf(w.Id);
  }

  /** Lightning link to the account. */
  public String getAccountUrl() {
    return Url.getOrgDomainUrl().toExternalForm() +
      '/lightning/r/Account/' +
      accountId +
      '/view';
  }

  /** Lightning link to the approval request (the approval can be decided there too); the account when none is pending. */
  public String getApprovalUrl() {
    String wi = getWorkitemId();
    return wi == null
      ? getAccountUrl()
      : Url.getOrgDomainUrl().toExternalForm() +
        '/lightning/r/ProcessInstanceWorkitem/' +
        wi +
        '/view';
  }

  /** Email service address from the custom label ("-" or blank = no buttons, link only). */
  public String getReplyAddress() {
    String a = System.Label.Account_Approval_Reply_Address;
    return (String.isBlank(a) || a == '-') ? null : a.trim();
  }

  public String getApproveHref() {
    return mailto('APPROVE', 'APPROVED');
  }

  public String getRejectHref() {
    return mailto('REJECT', 'REJECTED');
  }

  /**
   * Pre-filled email: the decision word in the subject plus "[AA-<AccountId>]", a comment line, then a
   * reference block that the AccountApprovalReply handler reads if the subject was changed.
   */
  private String mailto(String verb, String bodyWord) {
    String address = getReplyAddress();
    if (address == null) {
      return null;
    }
    Account a = account();
    String subject = verb + ' [AA-' + a.Id + '] ' + a.Name;
    String nl = '\r\n';
    String requestId = getWorkitemId();
    String body =
      bodyWord +
      nl +
      'Comments: ' +
      nl +
      nl +
      nl +
      'IMPORTANT: Press Send to ' +
      verb.toLowerCase() +
      ' this request.' +
      nl +
      'Do not edit or delete the text below this line.' +
      nl +
      nl +
      'For system use only -' +
      nl +
      'Account: ' +
      a.Name +
      nl +
      'Account ID: ' +
      a.Id +
      nl +
      (requestId == null ? '' : 'Approval Request ID: ' + requestId + nl) +
      (approverUserId == null
        ? ''
        : 'Approval User ID: ' + approverUserId + nl) +
      'Decision: ' +
      verb;
    return 'mailto:' +
      address +
      '?subject=' +
      enc(subject) +
      '&body=' +
      enc(body);
  }

  // ---------------------------------------------------------------- helpers

  /** Thousands separators and a fixed number of decimals, independent of the user's locale ("1,234,567.50"). */
  @TestVisible
  public static String fmt(Decimal d, Integer scale) {
    if (d == null) {
      return null;
    }
    String plain = d.setScale(scale, RoundingMode.HALF_UP).toPlainString();
    String sign = '';
    if (plain.startsWith('-')) {
      sign = '-';
      plain = plain.substring(1);
    }
    Integer dot = plain.indexOf('.');
    String intPart = dot < 0 ? plain : plain.substring(0, dot);
    String frac = dot < 0 ? '' : plain.substring(dot);
    String out = '';
    Integer n = intPart.length();
    for (Integer i = 0; i < n; i++) {
      out += intPart.substring(i, i + 1);
      // a comma after every digit that has a multiple of 3 digits to its right
      if (i < n - 1 && Math.mod(n - 1 - i, 3) == 0) {
        out += ',';
      }
    }
    return sign + out + frac;
  }

  private static String enc(String s) {
    return EncodingUtil.urlEncode(s, 'UTF-8').replace('+', '%20');
  }
}