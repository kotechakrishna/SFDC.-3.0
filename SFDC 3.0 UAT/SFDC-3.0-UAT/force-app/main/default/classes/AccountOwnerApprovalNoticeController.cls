/**
 * Data for the Account owner approval notice emails (UFRS Account 21): one Visualforce component
 * (AccountOwnerApprovalNotice) serves five notifications - submitted, step 1 approved, step 2 approved,
 * fully approved, rejected - selected by the "event" attribute. The five email templates are thin wrappers.
 *
 * without sharing: the email is rendered by the approval process as the acting user (submitter or
 * approver) and goes to the account owner. It is a fixed, read-only summary of the one account, so every
 * query is WITH SYSTEM_MODE on purpose (API 67 would otherwise apply the acting user's FLS and fail the
 * whole email on one hidden field; same reason as AccountApprovalEmailController). Nothing is written.
 */
public without sharing class AccountOwnerApprovalNoticeController {
  public static final String SUBMITTED = 'SUBMITTED';
  public static final String STEP1 = 'STEP1';
  public static final String STEP2 = 'STEP2';
  public static final String APPROVED = 'APPROVED';
  public static final String REJECTED = 'REJECTED';

  /** Test seam: replaces the ProcessInstanceStep query (the object cannot be inserted in a test). */
  @TestVisible
  private static List<ProcessInstanceStep> mockSteps;

  public Id accountId { get; set; }
  public String noticeEvent {
    get;
    set {
      noticeEvent = String.isBlank(value) ? SUBMITTED : value.trim().toUpperCase();
    }
  }

  public class Step {
    public Integer num { get; private set; }
    public String name { get; private set; }
    /** ok | wait | rejected | pending */
    public String state { get; private set; }
    Step(Integer num, String name, String state) {
      this.num = num;
      this.name = name;
      this.state = state;
    }
    public String getSymbol() {
      return state == 'ok'
        ? '✓'
        : (state == 'rejected' ? '✕' : String.valueOf(num));
    }
    public String getDotBackground() {
      return state == 'ok'
        ? '#17a34a'
        : (state == 'rejected'
            ? '#dc2626'
            : (state == 'wait' ? '#f59e0b' : '#e5e7eb'));
    }
    public String getDotColor() {
      return state == 'pending' ? '#6b7280' : '#ffffff';
    }
    public String getTextColor() {
      return state == 'pending' ? '#6b7280' : '#111827';
    }
    public String getStateLabel() {
      return state == 'ok'
        ? 'Approved'
        : (state == 'rejected'
            ? 'Rejected'
            : (state == 'wait' ? 'Waiting for review' : ''));
    }
    public String getStateColor() {
      return state == 'ok'
        ? '#17723a'
        : (state == 'rejected' ? '#b42318' : '#9a5b00');
    }
  }

  private Account acc;
  private Boolean rejectionLoaded = false;
  private String rejectedBy;
  private String rejectComment;
  private Integer rejectedStep;

  private Account account() {
    if (acc == null && accountId != null) {
      // toLabel: picklists are shown by their label, never the API value
      acc = [
        SELECT
          Id,
          Name,
          Owner.FirstName,
          Owner.LastName,
          RecordType.Name,
          toLabel(Line_of_Business__c),
          toLabel(Approval_Status__c),
          AccountNumber,
          Approval_Change_Summary__c,
          Approver_1__r.Name,
          Approver_2__r.Name,
          Approver_3__r.Name
        FROM Account
        WHERE Id = :accountId
        WITH SYSTEM_MODE
      ];
    }
    return acc;
  }

  public Account getAccount() {
    return account();
  }

  public String getOwnerName() {
    User o = account().Owner;
    if (o == null) {
      return 'there';
    }
    return String.isNotBlank(o.FirstName) ? o.FirstName : o.LastName;
  }

  public String getEventKey() {
    return (noticeEvent == STEP1 ||
      noticeEvent == STEP2 ||
      noticeEvent == APPROVED ||
      noticeEvent == REJECTED)
      ? noticeEvent
      : SUBMITTED;
  }

  // ---------------------------------------------------------------- acc-58 re-approval

  private AccountApprovalEmailController changeSource;

  /**
   * acc-58: re-approval of an active SAP customer (terms or requested-credit change). Same rule as the
   * approver email: the notice then shows only what changed instead of the whole account.
   */
  public Boolean getIsReapproval() {
    Account a = account();
    return a != null &&
      String.isNotBlank(a.AccountNumber) &&
      String.isNotBlank(a.Approval_Change_Summary__c);
  }

  /** Change rows parsed exactly as in the approver email (AccountApprovalEmailController). */
  private AccountApprovalEmailController changes() {
    if (changeSource == null) {
      changeSource = new AccountApprovalEmailController();
      changeSource.accountId = accountId;
    }
    return changeSource;
  }

  public List<AccountApprovalEmailController.ChangeRow> getChangeRows() {
    return getIsReapproval()
      ? changes().getChangeRows()
      : new List<AccountApprovalEmailController.ChangeRow>();
  }

  public String getChangedBy() {
    return getIsReapproval() ? changes().getChangedBy() : null;
  }

  /** "account" in the sentences, or "change" on a re-approval. */
  private String subjectNoun() {
    return getIsReapproval() ? 'change' : 'account';
  }

  // ---------------------------------------------------------------- badge + message

  public String getBadgeText() {
    String e = getEventKey();
    if (e == SUBMITTED && getIsReapproval()) {
      return 'Under Re-approval';
    }
    return e == STEP1
      ? 'Step 1 of 3 approved'
      : (e == STEP2
          ? 'Step 2 of 3 approved'
          : (e == APPROVED
              ? 'Approved'
              : (e == REJECTED ? 'Rejected' : 'Under Approval')));
  }

  /** EmailCard badge tone: success | danger | info | warning (standard email card colours). */
  public String getBadgeTone() {
    String e = getEventKey();
    if (e == APPROVED) {
      return 'success';
    }
    if (e == REJECTED) {
      return 'danger';
    }
    if (e == STEP1 || e == STEP2) {
      return 'info';
    }
    return 'warning';
  }

  /** Background, text and border colour of the badge - taken from the shared EmailCard kit. */
  private EmailCardController badgeKit() {
    EmailCardController kit = new EmailCardController();
    kit.toneName = getBadgeTone();
    return kit;
  }

  public String getBadgeBackground() {
    return badgeKit().badgeBackground;
  }
  public String getBadgeColor() {
    return badgeKit().badgeColor;
  }
  public String getBadgeBorder() {
    return badgeKit().badgeBorder;
  }

  public String getMessage() {
    String e = getEventKey();
    String noun = subjectNoun();
    if (e == STEP1) {
      return stepName(1) +
        ' approved your ' +
        noun +
        '. It is now with ' +
        stepName(2) +
        '.';
    }
    if (e == STEP2) {
      return stepName(2) +
        ' approved your ' +
        noun +
        '. It is now with ' +
        stepName(3) +
        ' for the final decision.';
    }
    if (e == APPROVED) {
      return 'Good news — all approvers have approved your ' + noun + '.';
    }
    if (e == REJECTED) {
      loadRejection();
      return (String.isNotBlank(rejectedBy) ? rejectedBy : stepName(rejectedStep)) +
        ' rejected your ' +
        noun +
        '.';
    }
    if (getIsReapproval()) {
      return 'Your change has been sent for re-approval. It is not sent to SAP until it is approved. We\'ll let you know as each approver responds.';
    }
    return 'Your account has been submitted for approval. We\'ll let you know as each approver responds.';
  }

  public Boolean getShowNext() {
    return getEventKey() == APPROVED;
  }

  public String getNextText() {
    return getIsReapproval()
      ? 'Next: the approved change can now be sent to SAP.'
      : 'Next: the account moves to Activation Pending and can be synced to SAP.';
  }

  public String getResubmitText() {
    return getIsReapproval()
      ? 'The change was not approved. Update it and save again to request a new approval.'
      : 'Update the account and submit it for approval again.';
  }

  public Boolean getShowReason() {
    if (getEventKey() != REJECTED) {
      return false;
    }
    loadRejection();
    return String.isNotBlank(rejectComment);
  }

  public String getReason() {
    return 'Reason: ' + rejectComment;
  }

  public Boolean getIsRejected() {
    return getEventKey() == REJECTED;
  }

  // ---------------------------------------------------------------- approval path

  /** The approval path rows; an approver with no user set is left out. */
  public List<Step> getSteps() {
    String e = getEventKey();
    List<String> states;
    if (e == STEP1) {
      states = new List<String>{ 'ok', 'wait', 'pending' };
    } else if (e == STEP2) {
      states = new List<String>{ 'ok', 'ok', 'wait' };
    } else if (e == APPROVED) {
      states = new List<String>{ 'ok', 'ok', 'ok' };
    } else if (e == REJECTED) {
      loadRejection();
      states = new List<String>();
      for (Integer i = 1; i <= 3; i++) {
        states.add(
          i < rejectedStep ? 'ok' : (i == rejectedStep ? 'rejected' : 'pending')
        );
      }
    } else {
      states = new List<String>{ 'wait', 'pending', 'pending' };
    }
    List<Step> out = new List<Step>();
    for (Integer i = 1; i <= 3; i++) {
      String n = approverName(i);
      if (String.isNotBlank(n)) {
        out.add(new Step(i, n, states[i - 1]));
      }
    }
    return out;
  }

  private String approverName(Integer i) {
    Account a = account();
    User u = i == 1
      ? a.Approver_1__r
      : (i == 2 ? a.Approver_2__r : a.Approver_3__r);
    return u == null ? null : u.Name;
  }

  /** Approver name for a sentence; "Approver N" when that lookup is empty. */
  private String stepName(Integer i) {
    String n = approverName(i);
    return String.isNotBlank(n) ? n : 'Approver ' + i;
  }

  /**
   * Rejecting actor, comment and step number from the account's latest approval request: the step is
   * the count of approved steps in that request + 1. When the rejection step is not visible yet, the
   * step comes from Approval Status (Submitted = 1, Secondary = 2, Final = 3).
   */
  private void loadRejection() {
    if (rejectionLoaded) {
      return;
    }
    rejectionLoaded = true;
    List<ProcessInstanceStep> steps = mockSteps != null
      ? mockSteps
      : [
          SELECT ProcessInstanceId, StepStatus, Comments, Actor.Name
          FROM ProcessInstanceStep
          WHERE
            ProcessInstance.TargetObjectId = :accountId
            AND StepStatus IN ('Approved', 'Rejected')
          WITH SYSTEM_MODE
          ORDER BY CreatedDate DESC, Id DESC
          LIMIT 50
        ];
    Id latest = steps.isEmpty() ? null : steps[0].ProcessInstanceId;
    Integer approvedCount = 0;
    Boolean found = false;
    for (ProcessInstanceStep s : steps) {
      if (s.ProcessInstanceId != latest) {
        continue;
      }
      if (s.StepStatus == 'Approved') {
        approvedCount++;
      } else if (!found) {
        found = true;
        rejectedBy = s.Actor == null ? null : s.Actor.Name;
        rejectComment = s.Comments;
      }
    }
    if (found) {
      rejectedStep = Math.min(3, approvedCount + 1);
    } else {
      // label equals API value for every Approval Status picklist entry
      String status = account().Approval_Status__c;
      rejectedStep = 'Under Final Approval'.equals(status)
        ? 3
        : ('Under Secondary Approval'.equals(status) ? 2 : 1);
    }
  }

  // ---------------------------------------------------------------- links

  public String getAccountUrl() {
    return Url.getOrgDomainUrl().toExternalForm() +
      '/lightning/r/Account/' +
      accountId +
      '/view';
  }
}