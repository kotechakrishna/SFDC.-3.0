@isTest
public class OrderWrapperTests {
    
    @isTest
    static void testOrderWrapperInitialization() {
        // Instantiate OrderWrapper
        OrderWrapper orderWrapper = new OrderWrapper();
        
        // Test Order property
        orderWrapper.Order = new OrderWrapper.Order();
        System.assertNotEquals(null, orderWrapper.Order);
        
        // Test OrderDetails
        orderWrapper.Order.OrderDetails = new OrderWrapper.OrderDetailsWrapper();
        orderWrapper.Order.OrderDetails.Order_type = 'Standard';
        orderWrapper.Order.OrderDetails.Sales_org = '001';
        orderWrapper.Order.OrderDetails.Dist_channel = '01';
        orderWrapper.Order.OrderDetails.Division = 'A1';
        orderWrapper.Order.OrderDetails.Sales_office = 'Office1';
        orderWrapper.Order.OrderDetails.Sales_group = 'Group1';
        orderWrapper.Order.OrderDetails.Sold_to = 'Customer1';
        orderWrapper.Order.OrderDetails.Ship_to = 'Address1';
        orderWrapper.Order.OrderDetails.Cust_ref_PO = 'PO123';
        orderWrapper.Order.OrderDetails.Cust_ref_PODate = Date.today();
        orderWrapper.Order.OrderDetails.Inco = 'FOB';
        orderWrapper.Order.OrderDetails.IncoLoc = 'Location';
        orderWrapper.Order.OrderDetails.Payment_Term = 'Net 30';
        orderWrapper.Order.OrderDetails.Opp_Code = 'OPP001';
        orderWrapper.Order.OrderDetails.Opp_Name = 'Opportunity1';
        orderWrapper.Order.OrderDetails.Order_Id = 'ORD001';
        orderWrapper.Order.OrderDetails.Opp_Id = 'OPP001';
        orderWrapper.Order.OrderDetails.Quantity = 100;
        orderWrapper.Order.OrderDetails.Amount = 1000.50;
        orderWrapper.Order.OrderDetails.SO_ref_Id = 'SO123';
        orderWrapper.Order.OrderDetails.Parent_Ord_Id = 'PORD001';
        orderWrapper.Order.OrderDetails.Parent_SO_ref_Id = 'PSO123';
        orderWrapper.Order.OrderDetails.Order_Reason = 'Routine';
        orderWrapper.Order.OrderDetails.Order_Status = 'Pending';
        orderWrapper.Order.OrderDetails.Attachment = new OrderWrapper.AttachmentWrapper();
        orderWrapper.Order.OrderDetails.Attachment.File_Name = 'File.txt';
        orderWrapper.Order.OrderDetails.Attachment.File_Base64 = 'Base64String';
        orderWrapper.Order.OrderDetails.Attachment.File_Type = 'txt';

        System.assertEquals('Standard', orderWrapper.Order.OrderDetails.Order_type);

        // Test OrderLineItems
        OrderWrapper.OrderLineItemWrapper lineItem = new OrderWrapper.OrderLineItemWrapper();
        lineItem.Material = new OrderWrapper.ProductWrapper();
        lineItem.Material.Product_Name = 'Product1';
        lineItem.Material.Product_Code = 'P001';
        lineItem.Qty = 10;
        lineItem.POSNR = 1;
        lineItem.Plant = 'Plant1';
        lineItem.Sch_date = Date.today();
        lineItem.Amount = 100.0;
        lineItem.Qual_level = 'A';
        lineItem.OLI_Id = 'OLI001';
        lineItem.Opp_Code = 'OPP001';

        orderWrapper.Order.OrderLineItems = new List<OrderWrapper.OrderLineItemWrapper>{lineItem};
        System.assertEquals(1, orderWrapper.Order.OrderLineItems.size());

        // Test OrderResponseWrapper
        /*OrderWrapper.OrderResponseWrapper orderResponse = new OrderWrapper.OrderResponseWrapper();
        orderResponse.status = 'success';
        orderResponse.message = 'Order created successfully';
        //orderResponse.Order_Id = 'ORD001';
        System.assertEquals('success', orderResponse.status);*/
    }
}