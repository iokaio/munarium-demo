-- SPDX-License-Identifier: Apache-2.0
-- Fictional Juniper Workshop history.
CREATE SCHEMA workshop;
CREATE TABLE workshop.work_orders (
    order_id bigint PRIMARY KEY,
    station_id bigint NOT NULL,
    effective_on date NOT NULL,
    units bigint NOT NULL
);
CREATE TABLE workshop.stations (
    station_id bigint PRIMARY KEY,
    station_name text NOT NULL,
    commissioned_on date NOT NULL
);
INSERT INTO workshop.stations VALUES (1, 'Juniper kiln', '2026-09-01');
INSERT INTO workshop.work_orders VALUES (101, 1, '2026-09-15', 12);
