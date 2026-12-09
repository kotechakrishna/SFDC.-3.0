@isTest
private class PgpSchemaUtilTest {

    @isTest
    static void resolvesPathsAndReportsMissing() {
        List<String> missing = new List<String>();
        Set<String> resolved = PgpSchemaUtil.resolvePaths(
            Account.SObjectType,
            new List<String>{ 'name', 'Owner.Name', 'Not_A_Field__c', 'Owner.Not_A_Field__c', 'Bogus.Name', 'A.B.C.D', ' ', null },
            missing
        );
        System.assert(resolved.contains('Name'), 'Field should use schema casing');
        System.assert(resolved.contains('Owner.Name'), 'Relationship path should resolve');
        System.assertEquals(2, resolved.size(), 'Only valid paths are returned');
        System.assertEquals(6, missing.size(), 'Invalid, blank and too-deep paths are reported');
        System.assertEquals(0, PgpSchemaUtil.resolvePaths(Account.SObjectType, null, missing).size(), 'Null list is safe');
    }

    @isTest
    static void listsUpdateableFields() {
        List<String> editable = PgpSchemaUtil.updateableFields(
            Account.SObjectType, new Set<String>{ 'Name', 'Owner.Name', 'CreatedDate', 'Not_A_Field__c' }
        );
        System.assertEquals(new List<String>{ 'Name' }, editable, 'Only updateable direct fields are listed');
    }

    @isTest
    static void buildsReadableErrors() {
        System.assertEquals('Boom', PgpSchemaUtil.auraError('Boom').getMessage(), 'Message is preserved');
        try {
            insert new Account();
            System.assert(false, 'Insert without Name must fail');
        } catch (DmlException e) {
            System.assertEquals(e.getDmlMessage(0), PgpSchemaUtil.auraError(e).getMessage(), 'DML message is used');
        }
        System.assertEquals('Plain', PgpSchemaUtil.auraError(new IllegalArgumentException('Plain')).getMessage(), 'Other exceptions keep their message');
    }
}