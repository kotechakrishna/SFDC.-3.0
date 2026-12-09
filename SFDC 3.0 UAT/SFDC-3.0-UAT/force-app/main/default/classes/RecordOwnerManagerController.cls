/**
 * Generic, object-agnostic controller for reassigning record ownership.
 * Works for any SObject (Account, Lead, Opportunity, ...) using dynamic
 * Apex (Schema describe + dynamic SOQL/DML) so no per-object controller
 * is required to support additional objects in the future.
 */
public with sharing class RecordOwnerManagerController {

    private static final String BULK_PERMISSION_SET_NAME = 'Allow_Bulk_Assignment';
    private static final Pattern FIELD_PATH_PATTERN = Pattern.compile('^[a-zA-Z0-9_]+(\\.[a-zA-Z0-9_]+)*$');
    private static final Integer MAX_RECORDS = 500;
    private static final Integer MAX_USER_RESULTS = 25;

    public class InitResult {
        @AuraEnabled public String objectApiName;
        @AuraEnabled public String objectLabel;
        @AuraEnabled public Boolean hasBulkPermission;
        @AuraEnabled public List<SObject> records;
    }

    public class UserOption {
        @AuraEnabled public Id userId;
        @AuraEnabled public String name;
    }

    public class OwnerAssignment {
        @AuraEnabled public Id recordId;
        @AuraEnabled public Id ownerId;
    }

    @AuraEnabled(cacheable=true)
    public static Boolean checkUserPermission() {
        try {
            List<PermissionSetAssignment> psaList = [
                SELECT Id
                FROM PermissionSetAssignment
                WHERE PermissionSet.Name = :BULK_PERMISSION_SET_NAME
                AND AssigneeId = :UserInfo.getUserId()
            ];
            return !psaList.isEmpty();
        } catch (Exception e) {
            throw new AuraHandledException('Error checking user permission: ' + e.getMessage());
        }
    }

    @AuraEnabled(cacheable=true)
    public static InitResult getInitData(String objectApiName, List<String> fieldPaths) {
        try {
            Schema.DescribeSObjectResult describeResult = describeObject(objectApiName);
            Boolean hasBulkPermission = checkUserPermission();

            InitResult result = new InitResult();
            result.objectApiName = describeResult.getName();
            result.objectLabel = describeResult.getLabel();
            result.hasBulkPermission = hasBulkPermission;
            result.records = queryRecords(describeResult.getName(), fieldPaths, hasBulkPermission);
            return result;
        } catch (AuraHandledException ahe) {
            throw ahe;
        } catch (Exception e) {
            throw new AuraHandledException('Error loading records: ' + e.getMessage());
        }
    }

    @AuraEnabled(cacheable=true)
    public static List<UserOption> searchUsers(String searchTerm) {
        try {
            String term = '%' + String.escapeSingleQuotes(searchTerm == null ? '' : searchTerm.trim()) + '%';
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
            return options;
        } catch (Exception e) {
            throw new AuraHandledException('Error searching users: ' + e.getMessage());
        }
    }

    @AuraEnabled
    public static void updateRecordOwners(String objectApiName, List<OwnerAssignment> assignments) {
        try {
            if (assignments == null || assignments.isEmpty()) {
                return;
            }
            Schema.DescribeSObjectResult describeResult = describeObject(objectApiName);
            Boolean hasBulkPermission = checkUserPermission();

            Map<Id, Id> recordIdToOwnerId = new Map<Id, Id>();
            for (OwnerAssignment assignment : assignments) {
                if (assignment.recordId == null || assignment.ownerId == null) {
                    continue;
                }
                recordIdToOwnerId.put(assignment.recordId, assignment.ownerId);
            }

            if (recordIdToOwnerId.isEmpty()) {
                return;
            }

            if (!hasBulkPermission) {
                enforceOwnRecordsOnly(describeResult.getName(), recordIdToOwnerId.keySet());
            }

            List<SObject> recordsToUpdate = new List<SObject>();
            for (Id recordId : recordIdToOwnerId.keySet()) {
                SObject record = describeResult.getSObjectType().newSObject(recordId);
                record.put('OwnerId', recordIdToOwnerId.get(recordId));
                recordsToUpdate.add(record);
            }

            List<Database.SaveResult> results = Database.update(recordsToUpdate, AccessLevel.USER_MODE);
            List<String> errors = new List<String>();
            for (Database.SaveResult sr : results) {
                if (!sr.isSuccess()) {
                    for (Database.Error err : sr.getErrors()) {
                        errors.add(err.getMessage());
                    }
                }
            }
            if (!errors.isEmpty()) {
                throw new AuraHandledException('Some records failed to update: ' + String.join(errors, '; '));
            }
        } catch (AuraHandledException ahe) {
            throw ahe;
        } catch (Exception e) {
            throw new AuraHandledException('Error updating owners: ' + e.getMessage());
        }
    }

    private static void enforceOwnRecordsOnly(String safeObjectApiName, Set<Id> recordIds) {
        Id currentUserId = UserInfo.getUserId();
        String soql = 'SELECT Id, OwnerId FROM ' + safeObjectApiName + ' WHERE Id IN :recordIds WITH USER_MODE';
        for (SObject existing : Database.query(soql)) {
            if (existing.get('OwnerId') != currentUserId) {
                throw new AuraHandledException('You do not have permission to reassign records you do not own.');
            }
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

    private static List<SObject> queryRecords(String safeObjectApiName, List<String> fieldPaths, Boolean hasBulkPermission) {
        Set<String> fieldSet = new Set<String>{ 'Id', 'OwnerId', 'Owner.Name' };
        if (fieldPaths != null) {
            for (String path : fieldPaths) {
                if (String.isBlank(path)) {
                    continue;
                }
                String trimmedPath = path.trim();
                if (!FIELD_PATH_PATTERN.matcher(trimmedPath).matches()) {
                    throw new AuraHandledException('Invalid field reference: ' + trimmedPath);
                }
                fieldSet.add(trimmedPath);
            }
        }

        Id currentUserId = UserInfo.getUserId();
        String soql = 'SELECT ' + String.join(new List<String>(fieldSet), ', ') +
            ' FROM ' + safeObjectApiName;
        if (!hasBulkPermission) {
            soql += ' WHERE OwnerId = :currentUserId';
        }
        soql += ' WITH USER_MODE ORDER BY LastModifiedDate DESC LIMIT ' + MAX_RECORDS;

        return Database.query(soql);
    }
}