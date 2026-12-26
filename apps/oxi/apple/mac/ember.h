// Cursor samples in flipped sidebar coordinates. No pixels at rest.
#pragma once
#include <math.h>
#include <stdint.h>
#include <stdbool.h>
typedef struct { double x,y,time; } EmberPoint;
typedef struct { double alpha; int ink; } EmberCell;
enum { EmberLimit = 14 };
static const double EmberLife = 0.42;
static double emberNoise(int i,int j) {
    uint32_t n = (uint32_t)i*0x9e3779b1u ^ (uint32_t)j*0x85ebca77u;
    n ^= n>>16; n *= 0x7feb352du; n ^= n>>15;
    return (n & 65535)/65536.0;
}
static double emberEase(double v) {
    v = fmin(1,fmax(0,v));
    return v*v*(3-2*v);
}
static double emberLight(const EmberPoint *trail,int count,double now,double x,double y,double radius) {
    double light = 0;
    for (int i=count-1;i>=0;--i) {
        double age = (now-trail[i].time)/EmberLife;
        if (age >= 1) break;
        double dx=x-trail[i].x, dy=y-trail[i].y;
        double falloff = 1-(dx*dx+dy*dy)/(radius*radius);
        if (falloff>0) light=fmax(light,falloff*falloff*emberEase(1-age));
    }
    return light;
}
static EmberCell emberSample(int i,int j,double light) {
    const double grain = emberNoise(i,j);
    if (light<=0 || grain > 0.20+0.52*light) return (EmberCell){0};
    return (EmberCell){light*(0.38+0.50*emberNoise(j,i+9)),
        grain<0.065 ? 2 : ((i+j)%3 ? 1 : 0)};
}
