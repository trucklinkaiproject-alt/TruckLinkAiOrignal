import 'package:flutter/material.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
import 'package:trucklinkai_orignal/Core/Utils/distanceEtaHelper.dart';

class Brokerdetailcontainer extends StatelessWidget {
  const Brokerdetailcontainer({
    super.key,
    required this.name,
    required this.location,
    required this.rating,
    required this.reviews,
    this.estTime = '',
    this.nearestDistanceKm,
    this.showDriverDistance = false,
    this.ontap,
    required this.brokerUid,
  });
  final String name;
  final String location;
  final String rating;
  final String reviews;
  final String estTime;
  final double? nearestDistanceKm;
  final bool showDriverDistance;
  final VoidCallback? ontap;
  final String brokerUid;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: ontap,
      child: Container(
        width: double.infinity,
        margin: EdgeInsets.only(bottom: 10, left: 20, right: 20),
        padding: EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          borderRadius: BorderRadius.circular(10),
        ),
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          leading: CircleAvatar(
            radius: 25,
            backgroundColor: Appcolors.primaryBlue,
            child: Text(
              name[0],
              style: TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          title: Text(
            name,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontSize: 14,
              fontWeight: FontWeight.bold,
            ),
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.star, color: Colors.amber, size: 15),
                  SizedBox(width: 5),
                  Text(
                    "$rating/5",
                    style: TextStyle(color: Colors.grey, fontSize: 10),
                  ),
                  Text(
                    "($reviews reviews)",
                    style: TextStyle(color: Colors.grey, fontSize: 10),
                  ),
                ],
              ),
              Row(
                children: [
                  Icon(
                    Icons.location_on,
                    color: const Color.fromARGB(255, 6, 6, 6),
                    size: 15,
                  ),
                  SizedBox(width: 5),
                  Text(
                    location,
                    style: TextStyle(color: Colors.grey, fontSize: 10),
                  ),
                ],
              ),
            ],
          ),
          trailing: showDriverDistance
              ? Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      nearestDistanceKm != null
                          ? "Nearest Available Driver"
                          : "Driver Distance",
                      style: TextStyle(
                        color: Colors.grey[600],
                        fontSize: 9.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      nearestDistanceKm != null
                          ? DistanceEtaHelper.formatApproximateDistance(
                              nearestDistanceKm!,
                            )
                          : "Distance Unavailable",
                      style: TextStyle(
                        color: nearestDistanceKm != null
                            ? Appcolors.primaryBlue
                            : Colors.grey[500],
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                )
              : Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      "Est Time ",
                      style: TextStyle(color: Colors.grey, fontSize: 10),
                    ),
                    Text(
                      estTime,
                      style: TextStyle(color: Colors.grey, fontSize: 10),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
