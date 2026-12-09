@isTest
public class NpdWrapperTest {

    @isTest
    static void testNpdWrapper() {
        // Create an instance of NpdWrapper
        NpdWrapper npdWrapper = new NpdWrapper();
        npdWrapper.Opportunity_Id = '005C00000asda'; // sample Opportunity ID
        npdWrapper.CUSTOMER_CODE = '0004200078';
        npdWrapper.sales_org = '2100';
        npdWrapper.division = '00';
        npdWrapper.Ship_to = '6000007';
        npdWrapper.Transaction_Type = 'ZNPD';
        npdWrapper.RFQ_ORD = 'RFQ001';
        npdWrapper.Stage = 'Initial';

        // Verify properties
        System.assertEquals('005C00000asda', npdWrapper.Opportunity_Id);
        System.assertEquals('0004200078', npdWrapper.CUSTOMER_CODE);
        System.assertEquals('2100', npdWrapper.sales_org);
        System.assertEquals('00', npdWrapper.division);
        System.assertEquals('6000007', npdWrapper.Ship_to);
        System.assertEquals('ZNPD', npdWrapper.Transaction_Type);
        System.assertEquals('RFQ001', npdWrapper.RFQ_ORD);
        System.assertEquals('Initial', npdWrapper.Stage);

        // Test getMap method
        Map<String, Object> mapResult = npdWrapper.getMap();
        System.assertNotEquals(null, mapResult);
        System.assertEquals(3, mapResult.size()); // should contain 3 keys
        System.assertEquals('005C00000asda', mapResult.get('Opportunity_Id'));
        System.assertEquals('RFQ001', mapResult.get('RFQ_ORD'));
        System.assertEquals('Initial', mapResult.get('Stage'));
    }

    @isTest
    static void testNpdResponseWrapper() {
        // Create an instance of NpdResponseWrapper
        NpdWrapper.NpdResponseWrapper responseWrapper = new NpdWrapper.NpdResponseWrapper('Success', 'Opportunity created successfully', '005C00000asda');

        // Verify properties
        System.assertEquals('Success', responseWrapper.Status);
        System.assertEquals('Opportunity created successfully', responseWrapper.Message);
        System.assertEquals('005C00000asda', responseWrapper.Opportunity_Id);
    }
}