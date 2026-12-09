/**
 * Generic, configuration-driven controller for the Generic Owner Manager LWC.
 *
 * A single controller supports every SObject the app is configured for (Lead, Account,
 * and any future object) through dynamic Apex: Schema.getGlobalDescribe() resolves the
 * SObject, Owner_Manager_Config__mdt supplies the fields/columns to query and display,
 * and Database.query()/Database.update() operate against the generic SObject type. No
 * object-specific SOQL or DML is hardcoded anywhere in this class.
 *
 * Security: the class runs "with sharing" so record visibility follows the running
 * user's sharing rules. All SOQL uses "WITH USER_MODE" and all DML uses
 * AccessLevel.USER_MODE, so field-level security and object CRUD permissions are
 * enforced for the running user on every query and update.
 */
public with sharing class GenericOwnerManagerController {

    private static final Integer MAX_RECORDS = 500;
    private static final Integer MAX_USER_RESULTS = 10;
    private static final Integer MAX_OWNER_RESULTS = 10;
    private static final String OWNER_TYPE_QUEUE = 'Queue';
    // Recognized Owner_Manager_Config__mdt.Filter_Scope__c values; any other/blank value means no extra scope.
    private static final String SCOPE_CREATED_BY_CURRENT_USER = 'CreatedByCurrentUser';
    // Mirrors the legacy BKR "pick a current owner, see only their records" flow, generalized
    // for any object: nothing is shown until a filterOwnerId is supplied by the LWC.
    private static final String SCOPE_SELECTED_OWNER = 'SelectedOwner';
    // Restricts to the running user's own OwnerId - so reassigning a record away from yourself
    // removes it from your own list on the next refresh, and it appears for the new owner the
    // next time *they* load this component (since the filter is always "my own records").
    private static final String SCOPE_OWNED_BY_CURRENT_USER = 'OwnedByCurrentUser';
    // Guards every dynamically interpolated field/relationship path against SOQL injection.
    private static final Pattern FIELD_PATH_PATTERN = Pattern.compile('^[A-Za-z][A-Za-z0-9_]*(\\.[A-Za-z][A-Za-z0-9_]*)*$');

    // ==================================================================================
    // Wrapper classes
    // ==================================================================================

    /** One datatable/query column, sourced from Owner_Manager_Config__mdt.Columns_Config__c. */
    public class ColumnDefinition {
        @AuraEnabled public String label;
        @AuraEnabled public String fieldName; // flat key used by lightning-datatable and the row map
        @AuraEnabled public String soqlPath;  // dot-notation path used in the dynamic SOQL query
        @AuraEnabled public String type;      // lightning-datatable column type (defaults to "text")
        @AuraEnabled public Boolean sortable;
    }

    /** Everything the LWC needs to render the header, cards, and datatable for one object. */
    public class ObjectConfiguration {
        @AuraEnabled public String objectApiName;
        @AuraEnabled public String objectLabel;
        @AuraEnabled public String objectLabelPlural;
        @AuraEnabled public String pageTitle;
        @AuraEnabled public String iconName;
        @AuraEnabled public List<ColumnDefinition> columns;
        // True when Filter_Scope__c = "SelectedOwner", telling the LWC to render the
        // "current owner" picker (BKR's flow) instead of loading records immediately.
        // Only takes effect when there is no recordId (see getRecords doc for precedence).
        @AuraEnabled public Boolean requiresOwnerSelection;
        // The flattened row key holding this object's display name (see resolveNameField) - the
        // LWC's search box filters the already-fetched rows on this key, generically for any
        // configured object, with no Lead/Account-specific code.
        @AuraEnabled public String nameFieldName;
    }

    /**
     * Lightweight option returned by the owner search used for the Current Owner/New Owner
     * lookups. Reused for both owner types: userId/name hold a User's Id/Name when searching
     * active Users, or a Queue's Group Id/Name when searching Queues (see searchOwners).
     */
    public class UserOption {
        @AuraEnabled public Id userId;
        @AuraEnabled public String name;
    }

    /**
     * One record's new-owner assignment, used to bulk-update possibly-different owners per record.
     *
     * updateOwners receives these as a JSON string (assignmentsJson), not as a native
     * List<OwnerAssignment> parameter. The platform's automatic action-parameter deserializer for
     * @AuraEnabled methods does not reliably populate fields on a custom Apex type nested inside a
     * List<> parameter - they silently stay null even though the client sends well-formed JSON
     * with the correct keys/values (confirmed via debug log: the wrapper instances already have
     * blank fields before the method body even runs), regardless of whether those fields are typed
     * as Id or String. Top-level scalar parameters, e.g. objectApiName here or getRecords's
     * recordId/filterOwnerId, are unaffected. Deserializing the JSON manually inside the method
     * body (JSON.deserialize) bypasses that automatic binder entirely and works reliably.
     */
    public class OwnerAssignment {
        @AuraEnabled public String recordId;
        @AuraEnabled public String newOwnerId;
    }

    /**
     * Outcome of updateOwners. Deliberately returned rather than thrown when some (but not all)
     * records fail: an @AuraEnabled method's whole transaction - including any already-applied
     * Database.update(allOrNone=false) partial successes - is automatically rolled back by the
     * platform the moment an unhandled exception reaches the top of the call stack, so throwing
     * here for a partial failure would silently discard the very successes allOrNone=false exists
     * to preserve (e.g. reassigning 10 Leads where 1 happens to be a Converted Lead Salesforce
     * categorically refuses to update - the other 9 must still go through). Genuine request-level
     * failures (bad input, nothing selected) still throw AuraHandledException as before, since
     * nothing has been written to the database yet at that point.
     */
    public class UpdateOwnersResult {
        @AuraEnabled public Integer successCount = 0;
        @AuraEnabled public List<String> failureMessages = new List<String>();
    }

    /**
     * Account-only "Related Records / Transfer Options" checkboxes, mirroring standard
     * Salesforce's Change Account Owner screen. Deserialized from optionsJson in
     * transferAccountOwners (see the parameter-binding note on OwnerAssignment above for why
     * this is JSON.deserialize'd manually rather than taken as a typed @AuraEnabled parameter).
     * Every flag defaults to false/unchecked, matching the LWC's default state.
     */
    public class AccountTransferOptions {
        @AuraEnabled public Boolean transferOpenOpportunities;
        @AuraEnabled public Boolean transferClosedOpportunities;
        @AuraEnabled public Boolean transferOpenCases;
        // Takes precedence over transferOpenCases when both are true - see transferRelatedCases.
        @AuraEnabled public Boolean transferAllCases;
        @AuraEnabled public Boolean transferContacts;
        @AuraEnabled public Boolean keepAccountTeam;
        @AuraEnabled public Boolean keepOpportunityTeam;
        @AuraEnabled public Boolean sendNotificationEmail;
    }

    // ==================================================================================
    // Public APIs
    // ==================================================================================

    /**
     * Returns the page title, icon, and column configuration for the requested object,
     * as defined by its active Owner_Manager_Config__mdt record.
     */
    @AuraEnabled(cacheable=true)
    public static ObjectConfiguration getConfiguration(String objectApiName) {
        try {
            Schema.DescribeSObjectResult describeResult = describeObject(objectApiName);
            Owner_Manager_Config__mdt configRecord = fetchConfigRecord(describeResult.getName());

            ObjectConfiguration config = new ObjectConfiguration();
            config.objectApiName = describeResult.getName();
            config.objectLabel = describeResult.getLabel();
            config.objectLabelPlural = describeResult.getLabelPlural();
            config.pageTitle = String.isNotBlank(configRecord.Page_Title__c)
                ? configRecord.Page_Title__c
                : describeResult.getLabel() + ' Owner Manager';
            config.iconName = String.isNotBlank(configRecord.Icon_Name__c)
                ? configRecord.Icon_Name__c
                : 'standard:default';
            config.columns = parseColumns(configRecord.Columns_Config__c, describeResult.getName());
            config.requiresOwnerSelection = SCOPE_SELECTED_OWNER.equals(configRecord.Filter_Scope__c);
            config.nameFieldName = resolveNameField(configRecord.Name_Field__c, describeResult);
            return config;
        } catch (AuraHandledException ahe) {
            throw ahe;
        } catch (Exception e) {
            throw new AuraHandledException('Error loading configuration: ' + e.getMessage());
        }
    }

    /**
     * Queries the records for the requested object using the fields defined in its
     * Owner_Manager_Config__mdt record, and returns them flattened into row maps that
     * lightning-datatable can consume directly (it does not support dotted relationship
     * field names, so "Owner.Name" style paths are resolved server-side into a flat key).
     *
     * recordId is the parent/business record the hosting Lightning Record Page is showing
     * (auto-supplied by the LWC's @api recordId when placed on a record page). filterOwnerId
     * is an explicit "Current Owner" (User or Queue) picked in the LWC's Owner Type/Current
     * Owner controls. Which, if any, narrows the result set follows this precedence:
     *   0. filterOwnerId is set - restricts to "OwnerId = :filterOwnerId" and skips every rule
     *      below entirely, for any object. Picking a Current Owner always wins over the object's
     *      configured default scope (including the Account Branch/Parent hierarchy rule and any
     *      Relationship_Field__c/recordId scoping): the whole point of picking one is to look at
     *      exactly that owner's records, regardless of what would otherwise be shown.
     * When filterOwnerId is not set, which of the below narrows the result set is entirely
     * configuration-driven via this object's Owner_Manager_Config__mdt record, with this
     * precedence:
     *   1. Filter_Scope__c = "OwnedByCurrentUser" on Account - restricts to a Branch/Parent
     *      Entity hierarchy rule based purely on ownership, regardless of recordId (so it applies
     *      identically whether the component is on a record page or a standalone list): owning a
     *      Parent Account (no ParentId) surfaces that Parent plus every one of its Branch
     *      Accounts, regardless of who owns each Branch; owning a Branch Account (has a ParentId)
     *      surfaces only that Branch, not its Parent (unless the running user separately owns the
     *      Parent too). Takes priority over case 2 below for Account specifically, so viewing an
     *      unrelated Account's record page never hides a Branch/Parent you actually own. Rows are
     *      also reordered (see groupAccountRecordsByParent) so each owned Parent's row always
     *      leads its own Branches, rather than being interleaved by LastModifiedDate.
     *   2. Relationship_Field__c + a non-null recordId - restricts to
     *      "<Relationship_Field__c> = :recordId" (e.g. Branch Accounts related to the current
     *      Entity Account via AccountInternal__c). Only reached when case 1 doesn't apply (i.e.
     *      the object isn't Account, or Account isn't using OwnedByCurrentUser).
     *   3. Filter_Scope__c = "CreatedByCurrentUser" - restricts to records the running user
     *      created (by CreatedById), regardless of current OwnerId.
     *   4. Filter_Scope__c = "OwnedByCurrentUser" (non-Account) - restricts to
     *      "OwnerId = :currentUserId". Reassigning a record away from yourself therefore removes
     *      it from your own list on the next refresh (see updateOwners's refreshApex call in the
     *      LWC), and it shows up for the new owner the next time *they* load this component.
     *   5. Filter_Scope__c = "SelectedOwner" - no filterOwnerId has been chosen yet (case 0 above
     *      already handles the case where one has), so this returns an empty list rather than
     *      every record, matching BKR's "select an owner first" UX.
     * An object with none of these configured, and no filterOwnerId, simply returns everything
     * sharing allows.
     *
     * Lead-specific, applied regardless of scope: Converted Leads (IsConverted = true) are
     * excluded; every other Lead status is returned.
     *
     * Account-specific, applied regardless of scope: Accounts whose Accout_Status__c =
     * "Inactive" are excluded; every other status, including blank, is shown.
     */
    @AuraEnabled(cacheable=true)
    public static List<Map<String, Object>> getRecords(String objectApiName, Id recordId, Id filterOwnerId) {
        try {
            Schema.DescribeSObjectResult describeResult = describeObject(objectApiName);
            Owner_Manager_Config__mdt configRecord = fetchConfigRecord(describeResult.getName());
            List<ColumnDefinition> columns = parseColumns(configRecord.Columns_Config__c, describeResult.getName());
            String nameField = resolveNameField(configRecord.Name_Field__c, describeResult);

            List<String> whereClauses = new List<String>();
            Id currentUserId = UserInfo.getUserId();
            // When set, the row whose Id matches this becomes the first row returned - used to
            // put the Parent Account row first in the Account Branch/Parent hierarchy special case.
            Id topRowId;
            // When true, every returned Parent Account (no ParentId) is moved immediately ahead
            // of its own Branch Accounts - see groupAccountRecordsByParent.
            Boolean groupAccountsByOwnedParent = false;

            if (filterOwnerId != null) {
                // An explicit Current Owner always wins over the object's configured default
                // scope, for every object - see case 0 in the doc comment above.
                whereClauses.add('OwnerId = :filterOwnerId');
            } else if (describeResult.getName() == 'Account' && SCOPE_OWNED_BY_CURRENT_USER.equals(configRecord.Filter_Scope__c)) {
                // Ownership alone governs visibility here, regardless of recordId, so it applies
                // identically whether the component is on a record page or a standalone list:
                // owning a Parent Account (no ParentId) surfaces that Parent plus every one of
                // its Branch Accounts, regardless of who owns each Branch; owning a Branch
                // Account (has a ParentId) surfaces only that Branch, not its Parent (unless the
                // running user separately owns the Parent too). Takes priority over the
                // Relationship_Field__c/recordId branch below so viewing an unrelated Account's
                // record page never hides a Branch/Parent the running user actually owns.
                Set<Id> parentIdsOwnedByUser = new Set<Id>();
                Set<Id> directIdsOwnedByUser = new Set<Id>();
                for (Account acc : [SELECT Id, ParentId FROM Account WHERE OwnerId = :currentUserId WITH USER_MODE]) {
                    if (acc.ParentId == null) {
                        parentIdsOwnedByUser.add(acc.Id);
                    } else {
                        directIdsOwnedByUser.add(acc.Id);
                    }
                }
                whereClauses.add('(Id IN :parentIdsOwnedByUser OR ParentId IN :parentIdsOwnedByUser OR Id IN :directIdsOwnedByUser)');
                groupAccountsByOwnedParent = true;
            } else if (String.isNotBlank(configRecord.Relationship_Field__c) && recordId != null) {
                String relationshipField = validateRelationshipField(configRecord.Relationship_Field__c, describeResult);
                if (describeResult.getName() == 'Account' && relationshipField == 'ParentId') {
                    Id hierarchyParentId = resolveAccountHierarchyParentId(recordId);
                    if (hierarchyParentId != null) {
                        // Selected record is a Branch Account: show the Parent plus the Branch itself.
                        topRowId = hierarchyParentId;
                        whereClauses.add('Id IN (:hierarchyParentId, :recordId)');
                    } else {
                        // Selected record is a Parent Account: show itself plus all its Branch Accounts.
                        topRowId = recordId;
                        whereClauses.add('(Id = :recordId OR ParentId = :recordId)');
                    }
                } else {
                    whereClauses.add(relationshipField + ' = :recordId');
                }
            } else if (SCOPE_CREATED_BY_CURRENT_USER.equals(configRecord.Filter_Scope__c)) {
                whereClauses.add('CreatedById = :currentUserId');
            } else if (SCOPE_OWNED_BY_CURRENT_USER.equals(configRecord.Filter_Scope__c)) {
                whereClauses.add('OwnerId = :currentUserId');
            } else if (SCOPE_SELECTED_OWNER.equals(configRecord.Filter_Scope__c)) {
                // filterOwnerId is null here (the case above already handles a non-null one), so
                // no owner has been chosen yet - matching BKR's "select an owner first" UX.
                return new List<Map<String, Object>>();
            }

            // Account-specific: Accounts whose Accout_Status__c = "Inactive" are excluded,
            // regardless of scope - every other status (including blank) is shown.
            if (describeResult.getName() == 'Account') {
                whereClauses.add('Accout_Status__c != \'Inactive\'');
            }

            // Lead-specific: Converted Leads (Status = Converted, i.e. IsConverted = true) are
            // never loaded, regardless of scope or Current Owner filter.
            if (describeResult.getName() == 'Lead') {
                whereClauses.add('IsConverted = false');
            }

            Set<String> soqlFields = new Set<String>{ 'Id', 'OwnerId', 'Owner.Name', nameField };
            for (ColumnDefinition col : columns) {
                soqlFields.add(col.soqlPath);
            }

            // WHERE must come before the WITH USER_MODE data-category clause.
            String query = 'SELECT ' + String.join(new List<String>(soqlFields), ', ') +
                ' FROM ' + describeResult.getName();
            if (!whereClauses.isEmpty()) {
                query += ' WHERE ' + String.join(whereClauses, ' AND ');
            }
            query += ' WITH USER_MODE' +
                ' ORDER BY LastModifiedDate DESC' +
                ' LIMIT ' + MAX_RECORDS;

            List<SObject> records = Database.query(query);
            if (topRowId != null) {
                records = moveRecordToFront(records, topRowId);
            } else if (groupAccountsByOwnedParent) {
                records = groupAccountRecordsByParent(records);
            }
            return flattenRecords(records, columns, nameField);
        } catch (AuraHandledException ahe) {
            throw ahe;
        } catch (Exception e) {
            throw new AuraHandledException('Error loading records: ' + e.getMessage());
        }
    }

    /** Searches active users by name for the owner lookup. */
    @AuraEnabled(cacheable=true)
    public static List<UserOption> searchUsers(String searchTerm) {
        System.debug('GOM DEBUG searchUsers called with searchTerm=' + searchTerm);
        try {
            String term = '%' + String.escapeSingleQuotes((searchTerm == null ? '' : searchTerm).trim()) + '%';
            List<UserOption> options = new List<UserOption>();
            for (User u : [
                SELECT Id, Name
                FROM User
                WHERE IsActive = true AND Name LIKE :term
                WITH USER_MODE
                ORDER BY Name ASC
                LIMIT :MAX_USER_RESULTS
            ]) {
                UserOption opt = new UserOption();
                opt.userId = u.Id;
                opt.name = u.Name;
                options.add(opt);
            }
            System.debug('GOM DEBUG searchUsers returning ' + options.size() + ' result(s): ' + options);
            return options;
        } catch (Exception e) {
            System.debug('GOM DEBUG searchUsers ERROR: ' + e.getMessage());
            throw new AuraHandledException('Error searching users: ' + e.getMessage());
        }
    }

    /**
     * Searches for candidate owners of the given type for the "Owner Type" picklist: active
     * Users by name, or Queues by name restricted to queues actually applicable to
     * objectApiName (via the QueueSobject junction), so a Queue configured only for Case, say,
     * never shows up while reassigning Leads. Backs both the Current Owner and New Owner
     * lookups in the LWC (userSearchInput). The row-level inline New Owner picker
     * (ownerSearchCell) searches Queues separately via lightning-record-picker instead, since
     * its declarative filter can't express the QueueSobject join - see that component's header
     * comment.
     */
    @AuraEnabled(cacheable=true)
    public static List<UserOption> searchOwners(String objectApiName, String ownerType, String searchTerm) {
        try {
            String term = '%' + String.escapeSingleQuotes((searchTerm == null ? '' : searchTerm).trim()) + '%';
            List<UserOption> options = new List<UserOption>();
            if (OWNER_TYPE_QUEUE.equalsIgnoreCase(ownerType)) {
                String safeObjectApiName = describeObject(objectApiName).getName();
                for (Group g : [
                    SELECT Id, Name
                    FROM Group
                    WHERE Type = 'Queue' AND Name LIKE :term
                        AND Id IN (SELECT QueueId FROM QueueSobject WHERE SobjectType = :safeObjectApiName)
                    WITH USER_MODE
                    ORDER BY Name ASC
                    LIMIT :MAX_OWNER_RESULTS
                ]) {
                    UserOption opt = new UserOption();
                    opt.userId = g.Id;
                    opt.name = g.Name;
                    options.add(opt);
                }
            } else {
                for (User u : [
                    SELECT Id, Name
                    FROM User
                    WHERE IsActive = true AND Name LIKE :term
                    WITH USER_MODE
                    ORDER BY Name ASC
                    LIMIT :MAX_OWNER_RESULTS
                ]) {
                    UserOption opt = new UserOption();
                    opt.userId = u.Id;
                    opt.name = u.Name;
                    options.add(opt);
                }
            }
            return options;
        } catch (AuraHandledException ahe) {
            throw ahe;
        } catch (Exception e) {
            throw new AuraHandledException('Error searching owners: ' + e.getMessage());
        }
    }

    /**
     * Bulk-updates OwnerId on the given records in a single DML operation. Each record can
     * be assigned a different new owner (used for per-row inline reassignment), or the same
     * owner repeated for every record (used for the "reassign all" bulk flow) - both cases
     * flow through this one generic, bulkified method. Works for any object via a generic
     * SObject built from the resolved SObjectType.
     *
     * Account-only, regardless of how many records are being reassigned (single or bulk):
     * before OwnerId changes, the current Owner.Name is captured into Previous_Owner__c
     * (bulk-queried once, not per record), and - only when sendEmail is true - the
     * Account_Owner_Change_Notification email is queued to each reassigned Account's related
     * Contacts once the update commits (see AccountOwnerChangeNotifier). sendEmail is ignored
     * for every other object (Lead, Opportunity, ...); their reassignment behavior is
     * unchanged.
     */
    @AuraEnabled
    public static UpdateOwnersResult updateOwners(String objectApiName, String assignmentsJson, Boolean sendEmail) {
        System.debug('GOM DEBUG updateOwners called for ' + objectApiName + ' with assignmentsJson=' + assignmentsJson);
        try {
            List<OwnerAssignment> assignments;
            try {
                assignments = (List<OwnerAssignment>) JSON.deserialize(assignmentsJson, List<OwnerAssignment>.class);
            } catch (Exception e) {
                throw new AuraHandledException('Invalid assignment data.');
            }
            if (assignments == null || assignments.isEmpty()) {
                throw new AuraHandledException('Select at least one record and a new owner before saving.');
            }
            Schema.DescribeSObjectResult describeResult = describeObject(objectApiName);
            Boolean isAccount = describeResult.getName() == 'Account';

            Map<Id, Id> ownerByRecordId = new Map<Id, Id>();
            for (Integer i = 0; i < assignments.size(); i++) {
                OwnerAssignment assignment = assignments[i];
                System.debug(
                    'GOM DEBUG updateOwners assignment[' + i + '] recordId=' + assignment.recordId +
                    ' newOwnerId=' + assignment.newOwnerId
                );
                if (String.isBlank(assignment.recordId) || String.isBlank(assignment.newOwnerId)) {
                    throw new AuraHandledException('Select at least one record and a new owner before saving.');
                }
                Id recordId = assignment.recordId;
                Id newOwnerId = assignment.newOwnerId;
                ownerByRecordId.put(recordId, newOwnerId);
            }

            // Account-only: capture each record's current Owner.Name before OwnerId changes, in
            // one bulk query (not per record), for Previous_Owner__c below.
            Map<Id, String> previousOwnerNameByAccountId = new Map<Id, String>();
            if (isAccount) {
                for (Account acc : [
                    SELECT Id, Owner.Name
                    FROM Account
                    WHERE Id IN :ownerByRecordId.keySet()
                    WITH USER_MODE
                ]) {
                    previousOwnerNameByAccountId.put(acc.Id, acc.Owner.Name);
                }
            }

            List<SObject> recordsToUpdate = new List<SObject>();
            for (Id recordId : ownerByRecordId.keySet()) {
                SObject record = describeResult.getSObjectType().newSObject(recordId);
                record.put('OwnerId', ownerByRecordId.get(recordId));
                if (isAccount) {
                    record.put('Previous_Owner__c', previousOwnerNameByAccountId.get(recordId));
                }
                recordsToUpdate.add(record);
            }

            // allOrNone=false so one record that Salesforce categorically refuses to update (most
            // notably a genuinely Converted Lead - the platform blocks every field, including
            // OwnerId, on those, with no permission or code-level way around it) doesn't roll back
            // reassignment for every other, perfectly valid record selected in the same bulk save.
            List<Database.SaveResult> results = Database.update(recordsToUpdate, false, AccessLevel.USER_MODE);
            UpdateOwnersResult result = new UpdateOwnersResult();
            Set<Id> successfulAccountIds = new Set<Id>();
            for (Integer i = 0; i < results.size(); i++) {
                Database.SaveResult sr = results[i];
                Id recordId = recordsToUpdate[i].Id;
                if (sr.isSuccess()) {
                    result.successCount++;
                    if (isAccount) {
                        successfulAccountIds.add(recordId);
                    }
                    continue;
                }
                for (Database.Error err : sr.getErrors()) {
                    String detail = err.getMessage();
                    if (detail != null && detail.toLowerCase().contains('cannot_update_converted_lead')) {
                        detail = 'Salesforce does not allow changing the owner of a Converted Lead.';
                    }
                    result.failureMessages.add(recordId + ': ' + detail);
                }
            }

            // Only the Accounts that actually saved should trigger a notification - never one that
            // failed to reassign in the first place.
            if (isAccount && sendEmail == true && !successfulAccountIds.isEmpty()) {
                AccountOwnerChangeNotifier.enqueueForAccounts(successfulAccountIds);
            }
            return result;
        } catch (AuraHandledException ahe) {
            throw ahe;
        } catch (Exception e) {
            throw new AuraHandledException('Error updating owners: ' + e.getMessage());
        }
    }

    /**
     * Account-only reassignment: updates OwnerId (+ Previous_Owner__c) on the selected Accounts
     * exactly like updateOwners, then optionally transfers related Opportunities/Cases/Contacts
     * and/or clears Account/Opportunity team members, per the "Related Records / Transfer
     * Options" checkboxes in the LWC. Used only when objectApiName is 'Account'; Lead,
     * Opportunity, and every other object continue to go through updateOwners unchanged.
     *
     * Each related Opportunity/Case/Contact only transfers when it is currently owned by that
     * specific Account's *previous* owner (captured before the Account update) - so a bulk
     * reassignment that mixes several Accounts with different prior owners never touches a
     * related record that already belonged to someone else. The new owner for every transferred
     * related record is always the same new owner just assigned to its own Account (per-Account,
     * not a single global value), so per-row and bulk reassignment both work correctly. Only
     * Accounts that were part of this call's assignments AND actually saved successfully are
     * ever considered for related-record transfer or team-member removal.
     *
     * All related-record work is bulk-safe: one SOQL query and one DML statement per related
     * object (Opportunity, Case, Contact, AccountTeamMember, OpportunityTeamMember), regardless
     * of how many Accounts were selected - no SOQL or DML inside a loop.
     */
    @AuraEnabled
    public static UpdateOwnersResult transferAccountOwners(String assignmentsJson, String optionsJson) {
        try {
            List<OwnerAssignment> assignments;
            try {
                assignments = (List<OwnerAssignment>) JSON.deserialize(assignmentsJson, List<OwnerAssignment>.class);
            } catch (Exception e) {
                throw new AuraHandledException('Invalid assignment data.');
            }
            if (assignments == null || assignments.isEmpty()) {
                throw new AuraHandledException('Select at least one record and a new owner before saving.');
            }
            AccountTransferOptions options;
            try {
                options = String.isNotBlank(optionsJson)
                    ? (AccountTransferOptions) JSON.deserialize(optionsJson, AccountTransferOptions.class)
                    : new AccountTransferOptions();
            } catch (Exception e) {
                throw new AuraHandledException('Invalid transfer options data.');
            }

            Map<Id, Id> ownerByAccountId = new Map<Id, Id>();
            for (OwnerAssignment assignment : assignments) {
                if (String.isBlank(assignment.recordId) || String.isBlank(assignment.newOwnerId)) {
                    throw new AuraHandledException('Select at least one record and a new owner before saving.');
                }
                ownerByAccountId.put((Id) assignment.recordId, (Id) assignment.newOwnerId);
            }

            // Captured once, before OwnerId changes: the prior owner (for related-record scoping)
            // and the prior Owner.Name (for Previous_Owner__c), per Account.
            Map<Id, Id> oldOwnerByAccountId = new Map<Id, Id>();
            Map<Id, String> previousOwnerNameByAccountId = new Map<Id, String>();
            for (Account acc : [
                SELECT Id, OwnerId, Owner.Name
                FROM Account
                WHERE Id IN :ownerByAccountId.keySet()
                WITH USER_MODE
            ]) {
                oldOwnerByAccountId.put(acc.Id, acc.OwnerId);
                previousOwnerNameByAccountId.put(acc.Id, acc.Owner.Name);
            }

            List<Account> accountsToUpdate = new List<Account>();
            for (Id accountId : ownerByAccountId.keySet()) {
                Account acc = new Account(Id = accountId);
                acc.OwnerId = ownerByAccountId.get(accountId);
                acc.Previous_Owner__c = previousOwnerNameByAccountId.get(accountId);
                accountsToUpdate.add(acc);
            }

            List<Database.SaveResult> accountResults = Database.update(accountsToUpdate, false, AccessLevel.USER_MODE);
            UpdateOwnersResult result = new UpdateOwnersResult();
            Set<Id> successfulAccountIds = new Set<Id>();
            for (Integer i = 0; i < accountResults.size(); i++) {
                Database.SaveResult sr = accountResults[i];
                Id accountId = accountsToUpdate[i].Id;
                if (sr.isSuccess()) {
                    result.successCount++;
                    successfulAccountIds.add(accountId);
                } else {
                    for (Database.Error err : sr.getErrors()) {
                        String detail = err.getMessage();
                        if (detail != null && detail.toLowerCase().contains('cannot_update_converted_lead')) {
                            detail = 'Salesforce does not allow changing the owner of a Converted Lead.';
                        }
                        result.failureMessages.add(accountId + ': ' + detail);
                    }
                }
            }

            if (!successfulAccountIds.isEmpty()) {
                transferRelatedOpportunities(successfulAccountIds, ownerByAccountId, oldOwnerByAccountId, options, result);
                transferRelatedCases(successfulAccountIds, ownerByAccountId, oldOwnerByAccountId, options, result);
                transferRelatedContacts(successfulAccountIds, ownerByAccountId, oldOwnerByAccountId, options, result);

                if (options.keepAccountTeam != true) {
                    removeAccountTeamMembers(successfulAccountIds);
                }
                if (options.sendNotificationEmail == true) {
                    AccountOwnerChangeNotifier.enqueueForAccounts(successfulAccountIds);
                }
            }

            return result;
        } catch (AuraHandledException ahe) {
            throw ahe;
        } catch (Exception e) {
            throw new AuraHandledException('Error transferring account owners: ' + e.getMessage());
        }
    }

    // ==================================================================================
    // Private helpers
    // ==================================================================================

    /**
     * Transfers Opportunities owned by each Account's previous owner to that Account's new
     * owner, when Transfer Open/Closed Opportunities is checked - one bulk query across every
     * successfully reassigned Account, filtered in memory (not per-Account SOQL) against each
     * Opportunity's own AccountId/prior-owner pairing, then one bulk Database.update. When
     * Keep Opportunity Teams is unchecked, OpportunityTeamMember rows are cleared, but only for
     * the Opportunities that actually transferred successfully here.
     */
    private static void transferRelatedOpportunities(
        Set<Id> successfulAccountIds,
        Map<Id, Id> ownerByAccountId,
        Map<Id, Id> oldOwnerByAccountId,
        AccountTransferOptions options,
        UpdateOwnersResult result
    ) {
        if (options.transferOpenOpportunities != true && options.transferClosedOpportunities != true) {
            return;
        }
        List<Opportunity> opportunitiesToUpdate = new List<Opportunity>();
        for (Opportunity opp : [
            SELECT Id, AccountId, OwnerId, IsClosed
            FROM Opportunity
            WHERE AccountId IN :successfulAccountIds
            WITH USER_MODE
        ]) {
            if (opp.OwnerId != oldOwnerByAccountId.get(opp.AccountId)) {
                continue;
            }
            Boolean include = opp.IsClosed
                ? options.transferClosedOpportunities == true
                : options.transferOpenOpportunities == true;
            if (!include) {
                continue;
            }
            Opportunity toUpdate = new Opportunity(Id = opp.Id);
            toUpdate.OwnerId = ownerByAccountId.get(opp.AccountId);
            opportunitiesToUpdate.add(toUpdate);
        }
        if (opportunitiesToUpdate.isEmpty()) {
            return;
        }

        List<Database.SaveResult> results = Database.update(opportunitiesToUpdate, false, AccessLevel.USER_MODE);
        Set<Id> transferredOpportunityIds = new Set<Id>();
        for (Integer i = 0; i < results.size(); i++) {
            Database.SaveResult sr = results[i];
            Id oppId = opportunitiesToUpdate[i].Id;
            if (sr.isSuccess()) {
                transferredOpportunityIds.add(oppId);
            } else {
                for (Database.Error err : sr.getErrors()) {
                    result.failureMessages.add('Opportunity ' + oppId + ': ' + err.getMessage());
                }
            }
        }

        if (options.keepOpportunityTeam != true && !transferredOpportunityIds.isEmpty()) {
            removeOpportunityTeamMembers(transferredOpportunityIds);
        }
    }

    /**
     * Transfers Cases owned by each Account's previous owner to that Account's new owner, when
     * Transfer Open Cases or Transfer All Cases is checked. Transfer All Cases takes precedence
     * over Transfer Open Cases when both are checked (every Case is included regardless of
     * IsClosed, rather than only the open ones).
     */
    private static void transferRelatedCases(
        Set<Id> successfulAccountIds,
        Map<Id, Id> ownerByAccountId,
        Map<Id, Id> oldOwnerByAccountId,
        AccountTransferOptions options,
        UpdateOwnersResult result
    ) {
        if (options.transferOpenCases != true && options.transferAllCases != true) {
            return;
        }
        List<Case> casesToUpdate = new List<Case>();
        for (Case c : [
            SELECT Id, AccountId, OwnerId, IsClosed
            FROM Case
            WHERE AccountId IN :successfulAccountIds
            WITH USER_MODE
        ]) {
            if (c.OwnerId != oldOwnerByAccountId.get(c.AccountId)) {
                continue;
            }
            Boolean include = options.transferAllCases == true
                ? true
                : (options.transferOpenCases == true && !c.IsClosed);
            if (!include) {
                continue;
            }
            Case toUpdate = new Case(Id = c.Id);
            toUpdate.OwnerId = ownerByAccountId.get(c.AccountId);
            casesToUpdate.add(toUpdate);
        }
        if (casesToUpdate.isEmpty()) {
            return;
        }

        List<Database.SaveResult> results = Database.update(casesToUpdate, false, AccessLevel.USER_MODE);
        for (Integer i = 0; i < results.size(); i++) {
            Database.SaveResult sr = results[i];
            if (!sr.isSuccess()) {
                Id caseId = casesToUpdate[i].Id;
                for (Database.Error err : sr.getErrors()) {
                    result.failureMessages.add('Case ' + caseId + ': ' + err.getMessage());
                }
            }
        }
    }

    /**
     * Transfers Contacts owned by each Account's previous owner to that Account's new owner,
     * when Transfer Related Contacts is checked. AccountOwnerChangeNotifier's own notification
     * email (see Send Notification Email) is unaffected by whether Contacts are transferred
     * here - it emails every related Contact with an email address regardless.
     */
    private static void transferRelatedContacts(
        Set<Id> successfulAccountIds,
        Map<Id, Id> ownerByAccountId,
        Map<Id, Id> oldOwnerByAccountId,
        AccountTransferOptions options,
        UpdateOwnersResult result
    ) {
        if (options.transferContacts != true) {
            return;
        }
        List<Contact> contactsToUpdate = new List<Contact>();
        for (Contact con : [
            SELECT Id, AccountId, OwnerId
            FROM Contact
            WHERE AccountId IN :successfulAccountIds
            WITH USER_MODE
        ]) {
            if (con.OwnerId != oldOwnerByAccountId.get(con.AccountId)) {
                continue;
            }
            Contact toUpdate = new Contact(Id = con.Id);
            toUpdate.OwnerId = ownerByAccountId.get(con.AccountId);
            contactsToUpdate.add(toUpdate);
        }
        if (contactsToUpdate.isEmpty()) {
            return;
        }

        List<Database.SaveResult> results = Database.update(contactsToUpdate, false, AccessLevel.USER_MODE);
        for (Integer i = 0; i < results.size(); i++) {
            Database.SaveResult sr = results[i];
            if (!sr.isSuccess()) {
                Id contactId = contactsToUpdate[i].Id;
                for (Database.Error err : sr.getErrors()) {
                    result.failureMessages.add('Contact ' + contactId + ': ' + err.getMessage());
                }
            }
        }
    }

    /** Deletes every AccountTeamMember on the given Accounts - used when Keep Account Team is unchecked. */
    private static void removeAccountTeamMembers(Set<Id> accountIds) {
        List<AccountTeamMember> members = [
            SELECT Id
            FROM AccountTeamMember
            WHERE AccountId IN :accountIds
            WITH USER_MODE
        ];
        if (!members.isEmpty()) {
            Database.delete(members, false, AccessLevel.USER_MODE);
        }
    }

    /** Deletes every OpportunityTeamMember on the given Opportunities - used when Keep Opportunity Teams is unchecked. */
    private static void removeOpportunityTeamMembers(Set<Id> opportunityIds) {
        List<OpportunityTeamMember> members = [
            SELECT Id
            FROM OpportunityTeamMember
            WHERE OpportunityId IN :opportunityIds
            WITH USER_MODE
        ];
        if (!members.isEmpty()) {
            Database.delete(members, false, AccessLevel.USER_MODE);
        }
    }

    private static Schema.DescribeSObjectResult describeObject(String objectApiName) {
        if (String.isBlank(objectApiName)) {
            throw new AuraHandledException('Object API name is required.');
        }
        Schema.SObjectType sObjType = Schema.getGlobalDescribe().get(objectApiName.trim());
        if (sObjType == null) {
            throw new AuraHandledException('Unknown object: ' + objectApiName);
        }
        return sObjType.getDescribe();
    }

    private static Owner_Manager_Config__mdt fetchConfigRecord(String safeObjectApiName) {
        List<Owner_Manager_Config__mdt> configs = [
            SELECT Page_Title__c, Icon_Name__c, Columns_Config__c, Filter_Scope__c, Relationship_Field__c, Name_Field__c
            FROM Owner_Manager_Config__mdt
            WHERE Object_Api_Name__c = :safeObjectApiName AND Is_Active__c = true
            LIMIT 1
        ];
        if (configs.isEmpty()) {
            throw new AuraHandledException(
                'No active Owner Manager configuration found for object: ' + safeObjectApiName
            );
        }
        return configs[0];
    }

    private static List<ColumnDefinition> parseColumns(String columnsJson, String safeObjectApiName) {
        if (String.isBlank(columnsJson)) {
            throw new AuraHandledException('No column configuration defined for ' + safeObjectApiName);
        }

        List<ColumnDefinition> columns;
        try {
            columns = (List<ColumnDefinition>) JSON.deserialize(columnsJson, List<ColumnDefinition>.class);
        } catch (Exception e) {
            throw new AuraHandledException('Invalid column configuration JSON for ' + safeObjectApiName);
        }

        for (ColumnDefinition col : columns) {
            if (String.isBlank(col.soqlPath) || !FIELD_PATH_PATTERN.matcher(col.soqlPath.trim()).matches()) {
                throw new AuraHandledException('Invalid field reference in configuration: ' + col.soqlPath);
            }
            col.soqlPath = col.soqlPath.trim();
            if (String.isBlank(col.fieldName)) {
                col.fieldName = col.soqlPath.replace('.', '_');
            }
            if (String.isBlank(col.type)) {
                col.type = 'text';
            }
            if (col.sortable == null) {
                col.sortable = true;
            }
        }
        return columns;
    }

    /**
     * Validates a configured Relationship_Field__c against both the injection-safe field
     * name pattern and the object's actual schema, so a mistyped or malicious config value
     * fails fast with a clear error rather than silently building bad SOQL.
     */
    private static String validateRelationshipField(String relationshipField, Schema.DescribeSObjectResult describeResult) {
        String safeField = relationshipField.trim();
        if (!FIELD_PATH_PATTERN.matcher(safeField).matches()
            || !describeResult.fields.getMap().containsKey(safeField)) {
            throw new AuraHandledException(
                'Invalid Relationship_Field__c "' + relationshipField + '" configured for ' + describeResult.getName()
            );
        }
        return safeField;
    }

    /**
     * Resolves which field on this object holds its display "name", for the generic record
     * search feature - defaults to "Name" (the platform's standard convention for every
     * standard/custom object's name field, not something specific to Lead or Account) when
     * Owner_Manager_Config__mdt.Name_Field__c is left blank. Validated the same way as
     * Relationship_Field__c, plus a same-object-only check (no dotted/relationship path),
     * since the name field is always local to the record itself.
     */
    private static String resolveNameField(String configuredNameField, Schema.DescribeSObjectResult describeResult) {
        String safeField = String.isNotBlank(configuredNameField) ? configuredNameField.trim() : 'Name';
        if (!FIELD_PATH_PATTERN.matcher(safeField).matches()
            || safeField.contains('.')
            || !describeResult.fields.getMap().containsKey(safeField)) {
            throw new AuraHandledException(
                'Invalid Name_Field__c "' + configuredNameField + '" configured for ' + describeResult.getName()
            );
        }
        return safeField;
    }

    /**
     * Resolves where the given Account sits in the Branch/Parent Entity hierarchy: returns its
     * ParentId when it's a Branch Account, or null when it's a Parent Account (or a standalone
     * Account with no ParentId). Used by getRecords to decide which hierarchy rows to include.
     */
    private static Id resolveAccountHierarchyParentId(Id accountId) {
        List<Account> accounts = [
            SELECT ParentId
            FROM Account
            WHERE Id = :accountId
            WITH USER_MODE
            LIMIT 1
        ];
        return accounts.isEmpty() ? null : accounts[0].ParentId;
    }

    /** Reorders records so the one matching frontRecordId is first, preserving the relative order of the rest. */
    private static List<SObject> moveRecordToFront(List<SObject> records, Id frontRecordId) {
        List<SObject> ordered = new List<SObject>();
        SObject frontRecord;
        for (SObject record : records) {
            if (record.Id == frontRecordId) {
                frontRecord = record;
            } else {
                ordered.add(record);
            }
        }
        if (frontRecord != null) {
            ordered.add(0, frontRecord);
        }
        return ordered;
    }

    /**
     * Reorders Account rows so that, for every Parent Account (no ParentId) present in the
     * result set, its row comes immediately before its own Branch Accounts (also present in the
     * result set) - used by the OwnedByCurrentUser ownership rule, where owning a Parent
     * surfaces every one of its Branches too, so the Parent should visibly lead its own group
     * rather than being sorted anywhere else by LastModifiedDate. Handles owning multiple
     * distinct Parents by giving each its own group, in their original relative order. Rows that
     * aren't part of any such group (a directly owned Branch whose Parent isn't itself owned, or
     * a non-hierarchy Account) keep their original relative order, appended after every group.
     */
    private static List<SObject> groupAccountRecordsByParent(List<SObject> records) {
        Set<Id> parentIds = new Set<Id>();
        for (SObject record : records) {
            if (record.get('ParentId') == null) {
                parentIds.add((Id) record.get('Id'));
            }
        }

        Map<Id, List<SObject>> branchesByParentId = new Map<Id, List<SObject>>();
        List<SObject> ungrouped = new List<SObject>();
        for (SObject record : records) {
            Id parentId = (Id) record.get('ParentId');
            if (parentId == null) {
                continue; // handled below, when placing the Parent row itself
            }
            if (parentIds.contains(parentId)) {
                if (!branchesByParentId.containsKey(parentId)) {
                    branchesByParentId.put(parentId, new List<SObject>());
                }
                branchesByParentId.get(parentId).add(record);
            } else {
                ungrouped.add(record);
            }
        }

        List<SObject> ordered = new List<SObject>();
        for (SObject record : records) {
            if (record.get('ParentId') != null) {
                continue;
            }
            ordered.add(record);
            Id id = (Id) record.get('Id');
            if (branchesByParentId.containsKey(id)) {
                ordered.addAll(branchesByParentId.get(id));
            }
        }
        ordered.addAll(ungrouped);
        return ordered;
    }

    private static List<Map<String, Object>> flattenRecords(List<SObject> records, List<ColumnDefinition> columns, String nameField) {
        List<Map<String, Object>> rows = new List<Map<String, Object>>();
        for (SObject record : records) {
            Map<String, Object> row = new Map<String, Object>();
            row.put('Id', record.Id);
            row.put('OwnerId', record.get('OwnerId'));
            row.put('OwnerName', resolveFieldValue(record, 'Owner.Name'));
            // Always present under this key regardless of whether the name field is also one of
            // the configured display columns, so the LWC's search box has a reliable key to read
            // for any object.
            row.put(nameField, resolveFieldValue(record, nameField));
            for (ColumnDefinition col : columns) {
                row.put(col.fieldName, resolveFieldValue(record, col.soqlPath));
            }
            rows.add(row);
        }
        return rows;
    }

    private static Object resolveFieldValue(SObject record, String path) {
        List<String> parts = path.split('\\.');
        SObject current = record;
        for (Integer i = 0; i < parts.size() - 1; i++) {
            if (current == null) {
                return null;
            }
            current = current.getSObject(parts[i]);
        }
        return current == null ? null : current.get(parts[parts.size() - 1]);
    }
}