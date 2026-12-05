import 'package:flutter/material.dart';

TimeOfDay todoTimeOfDay(int minute) =>
    TimeOfDay(hour: minute ~/ 60, minute: minute % 60);

Future<int?> pickTodoTime(BuildContext context, int minute) async {
  final time = await showTimePicker(
    context: context,
    initialTime: todoTimeOfDay(minute),
  );
  return time == null ? null : time.hour * 60 + time.minute;
}
