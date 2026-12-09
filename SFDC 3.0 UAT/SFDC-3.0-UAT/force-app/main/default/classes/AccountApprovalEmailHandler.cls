/**
 * Email Service "AccountApprovalReply" (UFRS Account 21): the Accept / Reject buttons in the
 * Account Approval Request email are mailto links to this service. The email subject carries the
 * action (APPROVE / REJECT) and a reference "[AA-<AccountId>]"; the body may hold the approver's
 * comment. Same pattern as QuoteApprovalEmailHandler, for the classic approval process
 * Account.Multi_Level_Account_Approval_Process.
 *
 * without sharing: the service runs as its "run as" user, who need not have access to the account or
 * to other users' approval work items. The sender is verified explicitly instead (below): the sender
 * must be the approver of the pending request (matched by the user's email address; members of the
 * approver queue and delegated approvers count). The approval history then shows the run-as user as
 * actor with "(by email from <approver>)" in the comment. Every query is WITH SYSTEM_MODE for the same
 * reason (API 67 would otherwise apply the run-as user's CRUD/FLS).
 *
 * Nothing changes (and the sender gets a bounce message) for an unknown sender, a non-approver, an
 * account without a pending approval or an already decided request.
 */
public without sharing class AccountApprovalEmailHandler implements Messaging.InboundEmailHandler {
  private static final Pattern REF = Pattern.compile(
    '\\[AA-([a-zA-Z0-9]{15,18})\\]'
  );
  private static final Pattern BODY_REF = Pattern.compile(
    'Account ID:\\s*([a-zA-Z0-9]{15,18})'
  );
  /** Only this process's steps can be decided by email (not e.g. the legacy Branch_Approval_Process). */
  @TestVisible
  private static final String APPROVAL_PROCESS = 'Multi_Level_Account_Approval_Process';

  public Messaging.InboundEmailResult handleInboundEmail(
    Messaging.InboundEmail email,
    Messaging.InboundEnvelope envelope
  ) {
    Messaging.InboundEmailResult result = new Messaging.InboundEmailResult();
    result.success = true;
    String sender = email.fromAddress == null
      ? ''
      : email.fromAddress.trim().toLowerCase();
    try {
      Id accountId = parseAccountId(email.subject, email.plainTextBody);
      String action = parseAction(email.subject, email.plainTextBody);
      if (accountId == null || action == null) {
        return fail(
          result,
          'The email was not recognised. Use the Accept or Reject button in the approval email and do not change the subject.'
        );
      }
      List<User> senders = [
        SELECT Id, Name
        FROM User
        WHERE Email = :sender AND IsActive = TRUE
        WITH SYSTEM_MODE
      ];
      if (senders.isEmpty()) {
        return fail(
          result,
          'No active Salesforce user has the email address ' + sender + '.'
        );
      }
      List<Account> accounts = [
        SELECT Id, Name
        FROM Account
        WHERE Id = :accountId
        WITH SYSTEM_MODE
      ];
      if (accounts.isEmpty()) {
        return fail(result, 'The account in the email could not be found.');
      }
      Account a = accounts[0];
      ProcessInstanceWorkitem item = testWorkitem != null
        ? testWorkitem
        : findWorkitem(accountId, senders);
      if (item == null) {
        return fail(
          result,
          'Account ' +
            a.Name +
            ' has no pending approval request for you (already decided, recalled, or assigned to someone else).'
        );
      }
      User approver = senderFor(item, senders);
      if (approver == null) {
        // several active users share this address and none of them is the approver: the sender is ambiguous
        return fail(
          result,
          'More than one active Salesforce user has the email address ' +
            sender +
            '. Approve or reject the request in Salesforce.'
        );
      }
      String comments = parseComments(email.plainTextBody);
      Approval.ProcessWorkitemRequest req = new Approval.ProcessWorkitemRequest();
      req.setWorkitemId(item.Id);
      req.setAction(action);
      req.setComments(
        (String.isBlank(comments) ? '' : comments + ' ') +
          '(by email from ' +
          approver.Name +
          ')'
      );
      Approval.ProcessResult pr = Approval.process(req);
      if (!pr.isSuccess()) {
        return fail(
          result,
          'Salesforce could not ' +
            action.toLowerCase() +
            ' account ' +
            a.Name +
            ': ' +
            pr.getErrors()[0].getMessage()
        );
      }
      recordDecision(a, action, approver, comments);
    } catch (Exception e) {
      return fail(
        result,
        'The approval email could not be processed: ' + e.getMessage()
      );
    }
    return result;
  }

  /** Tests only: a work item to use instead of a real pending approval (the org's data rules block one in tests). */
  @TestVisible
  private static ProcessInstanceWorkitem testWorkitem;

  /** Confirms the emailed decision. The real approver is recorded in the approval history comment. */
  @TestVisible
  private static void recordDecision(
    Account a,
    String action,
    User approver,
    String comments
  ) {
    confirm(approver.Id, a, action, comments);
  }

  /** "[AA-<AccountId>]" from the subject, else "Account ID: <id>" from the reference block of the body. */
  @TestVisible
  private static Id parseAccountId(String subject, String body) {
    for (String s : new List<String>{ subject, body }) {
      if (s == null) {
        continue;
      }
      Matcher m = REF.matcher(s);
      if (!m.find()) {
        m = BODY_REF.matcher(s);
        if (!m.find()) {
          continue;
        }
      }
      try {
        Id candidate = Id.valueOf(m.group(1));
        return candidate.getSObjectType() == Account.SObjectType
          ? candidate
          : null;
      } catch (Exception e) {
        return null;
      }
    }
    return null;
  }

  /** 'Approve' / 'Reject' from the subject's first word (APPROVE, ACCEPT, REJECT), else the body's first line. */
  @TestVisible
  private static String parseAction(String subject, String body) {
    String s = subject == null
      ? ''
      : subject.toUpperCase()
          .replaceAll('^\\s*((RE|FW|FWD|AW|WG)\\s*:\\s*)*', '');
    if (s.startsWith('APPROVE') || s.startsWith('ACCEPT')) {
      return 'Approve';
    }
    if (s.startsWith('REJECT')) {
      return 'Reject';
    }
    String first = body == null
      ? ''
      : body.trim().split('\n')[0].trim().toUpperCase();
    if (
      first.startsWith('APPROVE') ||
      first.startsWith('ACCEPT') ||
      first == 'YES'
    ) {
      return 'Approve';
    }
    if (first.startsWith('REJECT') || first == 'NO') {
      return 'Reject';
    }
    return null;
  }

  /** Text after the APPROVED / REJECTED line, without the 'Comments:' prompt and any quoted reply. */
  @TestVisible
  private static String parseComments(String body) {
    if (String.isBlank(body)) {
      return '';
    }
    List<String> keep = new List<String>();
    List<String> lines = body.replace('\r', '').split('\n');
    for (Integer i = 0; i < lines.size(); i++) {
      String l = lines[i].trim();
      if (
        i == 0 &&
        (l.toUpperCase().startsWith('APPROVE') ||
        l.toUpperCase().startsWith('ACCEPT') ||
        l.toUpperCase().startsWith('REJECT'))
      ) {
        continue;
      }
      if (
        l.startsWith('IMPORTANT:') ||
        l.startsWith('For system use only') ||
        l.startsWith('>') ||
        l.startsWith('-----Original') ||
        (l.startsWith('On ') && l.endsWith('wrote:')) ||
        l.startsWith('From:')
      ) {
        break;
      }
      l = l.replaceFirst('(?i)^comments?\\s*:\\s*', '');
      if (String.isNotBlank(l)) {
        keep.add(l);
      }
    }
    String c = String.join(keep, ' ').trim();
    // the approval comment field holds 4000 characters; keep room for the "(by email from ...)" suffix
    return c.length() > 3900 ? c.substring(0, 3900) : c;
  }

  /** Pending work item of the account that one of the sender users may decide (actor, queue member or delegate). */
  private static ProcessInstanceWorkitem findWorkitem(
    Id accountId,
    List<User> senders
  ) {
    Set<Id> me = new Map<Id, User>(senders).keySet();
    List<ProcessInstanceWorkitem> items = [
      SELECT Id, ActorId
      FROM ProcessInstanceWorkitem
      WHERE
        ProcessInstance.TargetObjectId = :accountId
        AND ProcessInstance.Status = 'Pending'
        AND ProcessInstance.ProcessDefinition.DeveloperName = :APPROVAL_PROCESS
      WITH SYSTEM_MODE
    ];
    if (items.isEmpty()) {
      return null;
    }
    Set<Id> queues = new Set<Id>();
    for (GroupMember gm : [
      SELECT GroupId
      FROM GroupMember
      WHERE UserOrGroupId IN :me
      WITH SYSTEM_MODE
    ]) {
      queues.add(gm.GroupId);
    }
    Set<Id> actors = new Set<Id>();
    for (ProcessInstanceWorkitem w : items) {
      actors.add(w.ActorId);
    }
    Map<Id, User> delegates = new Map<Id, User>(
      [
        SELECT Id, DelegatedApproverId
        FROM User
        WHERE Id IN :actors
        WITH SYSTEM_MODE
      ]
    );
    for (ProcessInstanceWorkitem w : items) {
      User actor = delegates.get(w.ActorId);
      if (
        me.contains(w.ActorId) ||
        queues.contains(w.ActorId) ||
        (actor != null && me.contains(actor.DelegatedApproverId))
      ) {
        return w;
      }
    }
    return null;
  }

  /** The sender user deciding the item: the actor if one matches, else the only sender (queue member / delegate); null when ambiguous. */
  @TestVisible
  private static User senderFor(
    ProcessInstanceWorkitem item,
    List<User> senders
  ) {
    for (User u : senders) {
      if (u.Id == item.ActorId) {
        return u;
      }
    }
    return senders.size() == 1 ? senders[0] : null;
  }

  private static void confirm(
    Id userId,
    Account a,
    String action,
    String comments
  ) {
    try {
      Messaging.SingleEmailMessage m = new Messaging.SingleEmailMessage();
      m.setTargetObjectId(userId);
      m.setSaveAsActivity(false);
      m.setSubject(
        'Account ' +
          a.Name +
          ' ' +
          (action == 'Approve' ? 'approved' : 'rejected')
      );
      m.setPlainTextBody(
        'Your decision was recorded: account ' +
          a.Name +
          ' was ' +
          (action == 'Approve' ? 'approved' : 'rejected') +
          '.' +
          (String.isBlank(comments) ? '' : '\nComment: ' + comments)
      );
      Messaging.sendEmail(new List<Messaging.Email>{ m }, false);
    } catch (Exception e) {
      System.debug(
        LoggingLevel.WARN,
        'Confirmation email not sent: ' + e.getMessage()
      );
    }
  }

  private static Messaging.InboundEmailResult fail(
    Messaging.InboundEmailResult r,
    String message
  ) {
    r.success = false;
    r.message = message;
    return r;
  }
}