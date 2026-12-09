@IsTest
private class EmailPicklistLabelControllerTest {

    private static EmailPicklistLabelController controller(String objectName, String fieldName, String value) {
        EmailPicklistLabelController c = new EmailPicklistLabelController();
        c.objectApiName = objectName;
        c.fieldApiName = fieldName;
        c.storedValue = value;
        c.fallbackText = 'N/A';
        return c;
    }

    @IsTest
    static void returnsLabelOfStoredValue() {
        Schema.PicklistEntry entry;
        for (Schema.PicklistEntry e : Sample_Request__c.Plant__c.getDescribe().getPicklistValues()) {
            if (e.isActive()) {
                entry = e;
                break;
            }
        }
        Assert.isNotNull(entry, 'Plant__c has active values');
        Assert.areEqual(entry.getLabel(), controller('Sample_Request__c', 'Plant__c', entry.getValue()).label);
    }

    @IsTest
    static void blankValueReturnsFallback() {
        Assert.areEqual('N/A', controller('Sample_Request__c', 'Plant__c', '').label);
        EmailPicklistLabelController noFallback = controller('Sample_Request__c', 'Plant__c', null);
        noFallback.fallbackText = null;
        Assert.areEqual('', noFallback.label);
    }

    @IsTest
    static void unknownValueObjectOrFieldReturnsStoredValue() {
        Assert.areEqual('XYZ-NOT-A-PLANT', controller('Sample_Request__c', 'Plant__c', 'XYZ-NOT-A-PLANT').label);
        Assert.areEqual('9110', controller('No_Such_Object__c', 'Plant__c', '9110').label);
        Assert.areEqual('9110', controller('Sample_Request__c', 'No_Such_Field__c', '9110').label);
        Assert.areEqual('9110', controller(null, null, '9110').label);
    }
}