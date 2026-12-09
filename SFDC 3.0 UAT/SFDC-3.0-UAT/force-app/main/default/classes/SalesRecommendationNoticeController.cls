/**
 * Data for the "Sales Recommendation" Visualforce email to Finance (UFRS Account 22): the recommendation
 * (estimated annual sales value, recommended credit limit, payment terms per Sales Area / Company Code),
 * a short account block, the approval comments (sales rep submit comment + each approver's comment) and
 * the lists of files attached / left out. Payment term rows come from AccountApprovalEmailController and
 * the file lists from SalesRecommendationNotifier.selectAttachments, so the body matches the email exactly.
 *
 * without sharing: the email is rendered as the user who finished the approval and goes to Finance, who
 * may not see every field. It is a fixed, read-only summary of one account, so every query is
 * WITH SYSTEM_MODE on purpose (same reason as AccountApprovalEmailController). Nothing is written.
 * No getter ever throws: a failure shows "-" (email rendering must not fail an approval).
 */
public without sharing class SalesRecommendationNoticeController {
  /** Test seam: replaces the ProcessInstanceStep query (the object cannot be inserted in a test). */
  @TestVisible
  private static List<ProcessInstanceStep> mockSteps;

  /**
   * Render guard: data is shown only while SalesRecommendationNotifier is building the email (it sets this
   * to true just around Messaging.sendEmail, which renders the template in the same transaction, and resets
   * it in a finally block). Any other render of the template or component (preview, another user) shows
   * dashes / empty lists. Public only because the notifier is another class; set it from nowhere else.
   */
  public static Boolean renderAllowed = false;
  /**
   * Accounts whose email is being retried without attachments (set by the notifier around the retry
   * sendEmail call): the body then says the documents could not be attached, and lists them all as files
   * to open in Salesforce.
   */
  public static Set<Id> attachmentsFailedIds = new Set<Id>();

  /** Set by the component attribute accountId. */
  public Id accountId { get; set; }

  /** Same shape as AccountApprovalEmailController.Row (that constructor is not visible here). */
  public class Row {
    public String label { get; set; }
    public String value { get; set; }
    Row(String label, Object value) {
      this.label = label;
      this.value = (value == null || String.valueOf(value).trim() == '')
        ? '-'
        : String.valueOf(value);
    }
  }

  private Account acc;
  private Boolean accLoaded = false;
  private AccountApprovalEmailController rowSource;
  private SalesRecommendationNotifier.Selection selection;

  private Account account() {
    if (!accLoaded) {
      accLoaded = true;
      if (accountId != null) {
        // toLabel: picklists are shown by their label, never the API value
        List<Account> found = [
          SELECT
            Id,
            Name,
            CurrencyIsoCode,
            AccountNumber,
            Owner.Name,
            toLabel(CSR__c),
            toLabel(Country__c),
            toLabel(Line_of_Business__c),
            toLabel(Partner_Function_Grouping__c),
            Annual_Sales_Value__c,
            Line_of_Credit_Requested__c
          FROM Account
          WHERE Id = :accountId
          WITH SYSTEM_MODE
        ];
        acc = found.isEmpty() ? null : found[0];
      }
    }
    return acc;
  }

  private SalesRecommendationNotifier.Selection files() {
    if (selection == null) {
      selection = SalesRecommendationNotifier.selectAttachments(accountId);
    }
    return selection;
  }

  private static List<Row> dash() {
    return new List<Row>{ new Row('-', null) };
  }

  // ---------------------------------------------------------------- header

  public String getAccountName() {
    try {
      return !renderAllowed || account() == null ? '-' : account().Name;
    } catch (Exception e) {
      return '-';
    }
  }

  public String getAccountUrl() {
    return !renderAllowed || accountId == null
      ? null
      : Url.getOrgDomainUrl().toExternalForm() + '/lightning/r/Account/' + accountId + '/view';
  }

  // ---------------------------------------------------------------- recommendation

  /**
   * Estimated Annual Sales Value, Credit Limit Recommended, then one Payment Terms row per active
   * Sales Area and per Company Code (the same rows as the approver email).
   */
  public List<Row> getRecommendationRows() {
    List<Row> rows = new List<Row>();
    try {
      Account a = renderAllowed ? account() : null;
      if (a == null) {
        return dash();
      }
      rows.add(
        new Row(
          'Estimated Annual Sales Value',
          a.Annual_Sales_Value__c == null
            ? null
            : 'USD ' + AccountApprovalEmailController.fmt(a.Annual_Sales_Value__c, 0)
        )
      );
      rows.add(
        new Row(
          'Credit Limit Recommended',
          a.Line_of_Credit_Requested__c == null
            ? null
            : a.CurrencyIsoCode + ' ' + AccountApprovalEmailController.fmt(a.Line_of_Credit_Requested__c, 2)
        )
      );
      if (rowSource == null) {
        rowSource = new AccountApprovalEmailController();
        rowSource.accountId = accountId;
      }
      for (AccountApprovalEmailController.Row r : rowSource.paymentTermRows()) {
        rows.add(new Row(r.label, r.value));
      }
    } catch (Exception e) {
      return rows.isEmpty() ? dash() : rows;
    }
    return rows;
  }

  // ---------------------------------------------------------------- account block

  public List<Row> getAccountRows() {
    try {
      Account a = renderAllowed ? account() : null;
      if (a == null) {
        return dash();
      }
      return new List<Row>{
        new Row('Account Name', a.Name),
        new Row('Customer Type', a.Partner_Function_Grouping__c),
        new Row('Account Owner', a.Owner == null ? null : a.Owner.Name),
        new Row('CSR', a.CSR__c),
        new Row('Country', a.Country__c),
        new Row('Line of Business', a.Line_of_Business__c),
        new Row('SAP Customer Number', a.AccountNumber)
      };
    } catch (Exception e) {
      return dash();
    }
  }

  // ---------------------------------------------------------------- approval comments

  /**
   * Comments of the latest approval request in order: the sales rep's submit comment ("Sales rep (name)")
   * and each approver's comment ("Name (Approved - step N)"). A single "-" row when there are none.
   */
  public List<Row> getCommentRows() {
    List<Row> rows = new List<Row>();
    try {
      if (!renderAllowed || accountId == null) {
        return dash();
      }
      List<ProcessInstanceStep> steps = mockSteps != null
        ? mockSteps
        : [
            SELECT ProcessInstanceId, StepStatus, Comments, Actor.Name
            FROM ProcessInstanceStep
            WHERE ProcessInstance.TargetObjectId = :accountId
            WITH SYSTEM_MODE
            ORDER BY CreatedDate DESC, Id DESC
            LIMIT 100
          ];
      if (steps.isEmpty()) {
        return dash();
      }
      Id latest = steps[0].ProcessInstanceId;
      // the query is newest first: walk it backwards to get the steps in order
      Integer decided = 0;
      for (Integer i = steps.size() - 1; i >= 0; i--) {
        ProcessInstanceStep s = steps[i];
        if (s.ProcessInstanceId != latest) {
          continue;
        }
        Boolean isDecision = 'Approved'.equals(s.StepStatus) || 'Rejected'.equals(s.StepStatus);
        if (isDecision) {
          decided++;
        }
        if (String.isBlank(s.Comments)) {
          continue;
        }
        String who = s.Actor == null ? '-' : s.Actor.Name;
        String label;
        if ('Started'.equals(s.StepStatus)) {
          label = 'Sales rep (' + who + ')';
        } else if (isDecision) {
          label = who + ' (' + s.StepStatus + ' - step ' + decided + ')';
        } else {
          label = who + ' (' + s.StepStatus + ')';
        }
        rows.add(new Row(label, s.Comments));
      }
    } catch (Exception e) {
      // fall through: show what we have
    }
    return rows.isEmpty() ? dash() : rows;
  }

  // ---------------------------------------------------------------- files

  /** True while the email is the retry without attachments: the body must say the documents could not be attached. */
  public Boolean getAttachmentsFailed() {
    return renderAllowed && accountId != null && attachmentsFailedIds.contains(accountId);
  }

  /** File names that are attached to the email (none when the attachments failed). */
  public List<String> getAttachedFiles() {
    try {
      if (!renderAllowed || getAttachmentsFailed()) {
        return new List<String>();
      }
      return files().attachedNames;
    } catch (Exception e) {
      return new List<String>();
    }
  }

  /**
   * File names not attached: those over the 10 MB / 20 file budget, plus all of them when the attachments
   * failed. The body tells Finance to open them in Salesforce.
   */
  public List<String> getSkippedFiles() {
    try {
      if (!renderAllowed) {
        return new List<String>();
      }
      if (getAttachmentsFailed()) {
        List<String> all = new List<String>(files().attachedNames);
        all.addAll(files().skippedNames);
        return all;
      }
      return files().skippedNames;
    } catch (Exception e) {
      return new List<String>();
    }
  }

  public Boolean getHasAttachedFiles() {
    return !getAttachedFiles().isEmpty();
  }

  public Boolean getHasSkippedFiles() {
    return !getSkippedFiles().isEmpty();
  }
}